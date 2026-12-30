import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/book_reader/book_themes.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/lookup/ask_answerers.dart';
import 'package:mangayomi/modules/lookup/ask_models_sheet.dart';
import 'package:mangayomi/modules/lookup/ask_questions.dart';
import 'package:mangayomi/modules/lookup/ask_settings.dart';
import 'package:mangayomi/modules/lookup/book_lookup.dart';
import 'package:mangayomi/modules/lookup/card_asks.dart';
import 'package:mangayomi/modules/lookup/dictionaries_screen.dart';
import 'package:mangayomi/modules/lookup/own_dictionaries.dart';
import 'package:mangayomi/modules/lookup/lookup_ask_view.dart';
import 'package:mangayomi/modules/lookup/lookup_card_frame.dart';
import 'package:mangayomi/modules/lookup/lookup_card_header.dart';
import 'package:mangayomi/modules/lookup/lookup_card_menus.dart';
import 'package:mangayomi/modules/lookup/lookup_card_parts.dart';
import 'package:mangayomi/modules/lookup/lookup_dictionary_view.dart';
import 'package:mangayomi/modules/lookup/lookup_keys.dart';
import 'package:mangayomi/modules/lookup/lookup_texts.dart';
import 'package:mangayomi/modules/lookup/lookup_session.dart';
import 'package:mangayomi/modules/lookup/lookup_sources.dart';
import 'package:mangayomi/modules/lookup/lookup_translation_view.dart';
import 'package:mangayomi/modules/lookup/offline_dictionary.dart';
import 'package:mangayomi/modules/lookup/say_word.dart';
import 'package:mangayomi/modules/lookup/saved_word.dart';
import 'package:mangayomi/modules/more/vocabulary/saved_word_actions.dart';
import 'package:mangayomi/modules/more/vocabulary/saved_word_sheet.dart';
import 'package:mangayomi/modules/lookup/translate_language.dart';
import 'package:mangayomi/modules/lookup/wiktionary.dart';
import 'package:mangayomi/modules/read_aloud/novel_tts_service.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class BookLookupCard extends ConsumerStatefulWidget {
  const BookLookupCard({
    super.key,
    required this.lookup,
    required BookTheme this.colors,
    required VoidCallback this.onClose,
    this.onHold,
    this.onFind,
    this.onWho,
    this.onRest,
  });

  const BookLookupCard.onPage({super.key, required this.lookup})
    : colors = null,
      onClose = null,
      onHold = null,
      onFind = null,
      onWho = null,
      onRest = null;

  final BookLookup lookup;

  final BookTheme? colors;
  final VoidCallback? onClose;

  bool get onPage => colors == null;

  final ValueChanged<String>? onFind;

  final ValueChanged<String>? onWho;

  final VoidCallback? onHold;

  final ValueChanged<double>? onRest;

  @override
  ConsumerState<BookLookupCard> createState() => _BookLookupCardState();
}

class _BookLookupCardState extends ConsumerState<BookLookupCard>
    with TickerProviderStateMixin {
  late final _session = LookupSession(ref);
  late final _word = CardWord(_session, accent: () => _o.accent);
  late final _asks = CardAsks(
    ref,
    _session,
    appLocale: () => Localizations.localeOf(context),
  );
  late final _motion = CardMotion(
    this,
    duration: () => ShioriMotion.of(context, ShioriMotion.standard),
    onLeaving: _voice.hush,
    onGone: () => widget.onClose?.call(),
  );
  final _voice = CardVoice();

  final _voiceWaits = NovelTtsService.instance.waiting;

  String _side = 'dictionary';

  final _places = <String, double>{};

  bool _inSettings = false;

  final _back = <({String term, bool fromBook, String side})>[];

  List<ChangeNotifier> get _parts => [_session, _word, _asks, _motion, _voice];

  static final _offline = Listenable.merge([
    OfflineDictionaryFiles.english.changed,
    OfflineDictionaryFiles.chinese.changed,
  ]);

  @override
  void initState() {
    super.initState();
    for (final part in _parts) {
      part.addListener(_redraw);
    }
    ref.listenManual(
      bookReaderOptionsProvider.select(cardSettings),
      (was, now) => _settingsChanged(was!, now),
    );
    LookupKeys.load().then((_) => _redraw());
    LookupKeys.changed.addListener(_keysChanged);
    ownDictionaries.addListener(_session.dictionariesChanged);
    _offline.addListener(_session.retryDictionaries);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Not in initState, Ask AI needs the app's language from context
    if (_session.gen > 0) return;
    _session.lookup = widget.lookup;
    _side = _firstSide(widget.lookup);
    _start(widget.lookup.term);
  }

  @override
  void didUpdateWidget(BookLookupCard old) {
    super.didUpdateWidget(old);
    final l = widget.lookup, was = old.lookup;
    if (identical(l, was)) return;
    _session.lookup = l;
    _motion.stay();
    if (l.text != was.text ||
        l.sentence != was.sentence ||
        l.book.cfi != was.book.cfi ||
        l.ask && _back.isNotEmpty) {
      _back.clear();
      _asks.close();
      _session
        ..leave()
        ..forgetTried();
      _side = _firstSide(l);
      _start(l.term);
    } else if (l.ask && _side != 'ask') {
      _side = 'ask';
      _asks.open();
    }
    _motion.place();
  }

  @override
  void dispose() {
    LookupKeys.changed.removeListener(_keysChanged);
    ownDictionaries.removeListener(_session.dictionariesChanged);
    _offline.removeListener(_session.retryDictionaries);
    _voice.hush();
    if (!_voiceWaits) NovelTtsService.instance.goOn();
    for (final part in _parts) {
      part.dispose();
    }
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  BookReaderOptions get _o => ref.read(bookReaderOptionsProvider);

  void _set(void Function(BookReaderOptions o) change) =>
      ref.read(bookReaderOptionsProvider.notifier).set(change);

  String _firstSide(BookLookup l) => l.ask
      ? 'ask'
      : lookupIsShort(l.term)
      ? _o.lookupSide
      : 'translate';

  void _start(String term, {bool fromBook = true}) {
    _voice.hush();
    _places.clear();
    _motion.reset();
    _session.start(term, fromBook: fromBook);
    final short = _session.subject.short;
    if (_side == 'dictionary' &&
        (!short || _session.entries.lookup.ids.isEmpty)) {
      _side = 'translate';
    }
    if (_side == 'ask') _asks.open();
    _word.look();
  }

  void _settingsChanged(CardSettings was, CardSettings now) {
    if (!mounted) return;
    setState(() => _session.settingsChanged(was, now));
    if (now.service != was.service && !_inSettings && _side == 'ask') {
      _asks.askAnew();
    }
  }

  void _keysChanged() {
    if (!mounted) return;
    setState(_session.keysChanged);
    if (!_inSettings && _side == 'ask') _asks.askFailed();
  }

  Future<void> _openSettings(Future<void> Function() sheet) async {
    final was = _asks.answerer;
    _inSettings = true;
    await sheet();
    _inSettings = false;
    if (!mounted) return;
    setState(() {});
    if (_side == 'ask' && _asks.answerer != was) _asks.askAnew();
  }

  Future<void> _otherModel(String service) => _openSettings(() async {
    if (await changeAskModel(context, service) && mounted) {
      if (_side == 'translate') _session.retryTranslation();
    }
  });

  void _writing() {
    widget.onHold?.call();
    if (!widget.onPage) _motion.open();
  }

  bool get _expanded => widget.onPage || _motion.expanded;

  VoidCallback? get _unfold => widget.onPage ? null : _motion.unfold;

  void _open(String word, {required bool fromBook}) {
    final term = lookupTerm(word);
    final s = _session.subject;
    if (term.isEmpty || term.toLowerCase() == s.term.toLowerCase()) return;
    _back.add((term: s.term, fromBook: s.fromBook, side: _side));
    setState(() {
      _side = 'dictionary';
      _start(term, fromBook: fromBook);
    });
  }

  void _goBack() {
    if (_back.isEmpty) return;
    final last = _back.removeLast();
    setState(() {
      _side = last.side;
      _start(last.term, fromBook: last.fromBook);
    });
  }

  void _setSide(String side) {
    if (side == _side) return;
    final text = _motion.text;
    if (text.hasClients) _places[_side] = text.offset;
    setState(() {
      _side = side;
      if (side == 'ask') _asks.open();
    });
    if (side == 'dictionary' && _session.match == null) _session.mark();
    if (_places[side] case final place? when place > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || side != _side || !text.hasClients) return;
        text.jumpTo(math.min(place, text.position.maxScrollExtent));
      });
    }
    if (_session.subject.short && side != 'ask') {
      _set((o) => o.lookupSide = side);
    }
  }

  Future<void> _speak() async {
    final s = _session.subject;
    if (!s.short) return _voice.say(s.text, s.language);
    await sayWord(
      s.term,
      s.language,
      us: _o.accent == 'us',
      entries: [_session.entryShown, _session.entries.best],
      wanted: () => mounted && identical(s, _session.subject),
    );
  }

  String get _query {
    final s = _session.subject;
    return s.short ? s.term : s.text;
  }

  void _flip() {
    final edge = _motion.top ? 'bottom' : 'top';
    _set((o) => o.lookupEdge = edge);
    _motion.flip();
  }

  bool _sendingCard = false;

  Future<void> _anki() async {
    final l10n = context.l10n;
    final there = _word.saved;
    if (there != null && there.ankiSent != null) {
      return _openSettings(
        () => showSavedWord(
          context,
          ref,
          there,
          onDelete: () => unawaited(_word.toggle(l10n)),
        ),
      );
    }
    final o = _o;
    // Grab the picture now, the video resumes once the card closes
    final picture = o.ankiPicture ? widget.lookup.picture?.call() : null;
    picture?.ignore();
    setState(() => _sendingCard = true);
    try {
      final word = await _word.keep(l10n);
      if (word != null) await sendCard(word, o, l10n, picture: picture);
    } finally {
      if (mounted) setState(() => _sendingCard = false);
    }
  }

  Future<void> _copy() async {
    final copied = context.l10n.book_copied;
    await Clipboard.setData(ClipboardData(text: _session.subject.text));
    botToast(copied, second: 2);
  }

  Future<void> _pickLanguage(BuildContext at, {bool second = false}) =>
      pickTranslateLanguage(
        at,
        ref,
        source: bookLanguage(widget.lookup.lang),
        second: second,
      );

  Future<void> _pickFromMore(BuildContext button) async {
    final book = _side == 'ask' ? _asks.languageOfBook : null;
    final picked = await moreMenu(
      button,
      search: _session.subject.text.length <= 200,
      find: widget.onFind != null,
      top: widget.onPage ? null : _motion.top,
      answers: book == null
          ? null
          : (app: _asks.appLanguage, book: book, inBook: _asks.answersInBook),
    );
    if (!mounted) return;
    switch (picked) {
      case cardFind:
        widget.onFind?.call(_query);
      case cardWeb:
        await searchGoogle(_query);
      case cardMore:
        _flip();
      case 'app' || 'book':
        _asks.answerInBook(picked == 'book');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    if (colors == null) return _onPage(context);
    return LookupCardFrame(
      _motion,
      lookup: widget.lookup,
      edge: _o.lookupEdge,
      tall: _side == 'ask',
      colors: colors,
      head: _head,
      body: _body,
      foot: _foot,
      onRest: widget.onRest,
    );
  }

  Widget _onPage(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 560;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.5,
            child: Builder(builder: (context) => _head(context, wide: wide)),
          ),
          Expanded(child: _body(context)),
          _foot(context, wide: wide),
        ],
      ),
    );
  }

  Widget _head(BuildContext context, {required bool wide}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _header(context, wide: wide),
      if (!wide) _source(context),
    ],
  );

  Widget _body(BuildContext context) => switch (_side) {
    'ask' => _askSide(context),
    'dictionary' when _session.subject.short => _dictionarySide(context),
    _ => _translationSide(context),
  };

  Widget _foot(BuildContext context, {required bool wide}) => LookupSides(
    shown: _side,
    short: _session.subject.short,
    onSide: _setSide,
    onMore: _pickFromMore,
    beside: wide,
  );

  String _subtitle(BuildContext context) {
    final step = _session.common;
    return [
      _session.subtitle,
      if (step != null && _session.subject.short)
        context.l10n.lookup_top_words(
          step < 10000
              ? '$step'
              : NumberFormat.decimalPattern(
                  Localizations.localeOf(context).toLanguageTag(),
                ).format(step),
        ),
    ].where((s) => s.isNotEmpty).join(' · ');
  }

  Widget _header(BuildContext context, {required bool wide}) {
    final l10n = context.l10n;
    final s = _session.subject;
    final saying = !s.short && _voice.value == s.text;
    final saved = _word.saved != null;
    return LookupCardHeader(
      s.short ? s.term : s.text,
      passage: !s.short,
      whole: _expanded,
      top: _motion.top,
      onPage: widget.onPage,
      onBack: _back.isEmpty ? null : _goBack,
      sub: wide ? LookupCardSubtitle(_subtitle(context)) : null,
      pills: wide ? [?_clearAsk(), ..._pills(context)] : const [],
      actions: [
        if (NovelTtsService.instance.isSupported || isIOS)
          CardIconButton(
            saying ? Symbols.stop_rounded : Symbols.volume_up_rounded,
            saying ? l10n.ask_stop : l10n.book_lookup_speak,
            _speak,
            on: saying,
          ),
        if (_o.ankiButton && (isIOS || isDesktop) && s.fromBook && s.short)
          CardIconButton(
            Symbols.playing_cards_rounded,
            _word.saved?.ankiSent != null ? l10n.anki_added : l10n.anki_add,
            _sendingCard ? null : _anki,
            on: _word.saved?.ankiSent != null,
          ),
        if (s.fromBook && s.short)
          CardIconButton(
            saved
                ? Symbols.bookmark_added_rounded
                : Symbols.bookmark_add_rounded,
            saved ? l10n.book_lookup_remove : l10n.book_lookup_save,
            () => _word.toggle(context.l10n),
            on: saved,
          ),
        if (!s.short)
          CardIconButton(
            Symbols.content_copy_rounded,
            l10n.book_lookup_copy_text,
            _copy,
          ),
        if (!widget.onPage)
          CardIconButton(
            Symbols.close_rounded,
            MaterialLocalizations.of(context).closeButtonTooltip,
            _motion.dismiss,
          ),
      ],
    );
  }

  Widget _source(BuildContext context) => LookupCardSource(
    _subtitle(context),
    clear: _clearAsk(),
    pills: _pills(context),
    onPage: widget.onPage,
  );

  Widget? _clearAsk() {
    final ask = _side == 'ask' && _asks.service.isNotEmpty
        ? _asks.current
        : null;
    if (ask == null) return null;
    return ClearAskButton(
      ask,
      onPressed: () {
        _voice.hush();
        ask.clear();
      },
    );
  }

  List<Widget> _pills(BuildContext context) {
    if (_side == 'ask') {
      return [
        if (_asks.service case final id when id.isNotEmpty)
          servicePill(
            context,
            id,
            (pill) => pickCardService(pill, ref, _asks, _openSettings),
          ),
      ];
    }
    if (_side == 'dictionary' && _session.subject.short) {
      return [
        dictionaryPill(
          context,
          _session.dictionary,
          (pill) => pickCardDictionary(pill, _session),
        ),
      ];
    }
    final t = _session.translations;
    return translationPills(
      context,
      _o,
      target: t.target,
      translator: t.translator,
      onLanguage: (pill) =>
          _pickLanguage(pill, second: t.target != translateTarget(_o)),
      onTranslator: (pill) =>
          pickCardTranslator(pill, ref, _session, _openSettings),
    );
  }

  Widget _scroll(Widget child) {
    final text = _word.earlier == null || _side == 'ask'
        ? child
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [EarlierEntry(_word), const SizedBox(height: 4), child],
          );
    return widget.onPage
        ? SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              ShioriSpace.s16,
              ShioriSpace.s4,
              ShioriSpace.s16,
              ShioriSpace.s12,
            ),
            child: text,
          )
        : CardText(_motion, child: text);
  }

  Widget _dictionarySide(BuildContext context) {
    final l = widget.lookup;
    final s = _session.subject;
    final entries = _session.entries;
    return LookupDictionaryView(
      key: ValueKey(_session.gen),
      term: s.term,
      parts: {
        if (s.term == l.term) ...l.words.where((w) => w != l.term),
        ...partsToLookUp(s.term),
      }.take(10).toList(),
      lookup: entries.lookup,
      shown: _session.picked,
      match: _session.match,
      phrase: entries.phrase,
      translation: () => _session.translations.word,
      dictionaryName: (id) => dictionaryLabel(context, id),
      translatorName: translatorLabel(
        context,
        _session.translations.translator,
        _o,
      ),
      expanded: _expanded,
      withSentence: s.sentence.isNotEmpty,
      scroll: _scroll,
      onMore: _unfold,
      onLookUp: _open,
      onRetry: _session.retryDictionaries,
      onDictionaries: () =>
          openDictionaries(context, dictionaryGroup(s.lang, s.term)),
    );
  }

  Widget _translationSide(BuildContext context) {
    final s = _session.subject;
    final t = _session.translations;
    return LookupTranslationView(
      key: ValueKey(_session.gen),
      text: s.text,
      short: s.short,
      sentenceText: s.sentence,
      word: t.word,
      sentence: t.sentence,
      here: t.here,
      explainable: t.explainable,
      onExplain: () => setState(() => _session.translations.explain(_o)),
      translator: t.translator,
      translatorName: (id) => translatorLabel(context, id, _o),
      fallback: fallbackTranslator(t.translator, _o),
      target: t.target,
      expanded: _expanded,
      scroll: _scroll,
      onMore: _unfold,
      onRetry: _session.retryTranslation,
      onGoOn: _session.goOnTranslating,
      onSecond: () => _pickLanguage(context, second: true),
      onTry: _session.tryTranslator,
      onOtherModel: _otherModel,
      onOtherTranslator: (button) =>
          pickCardTranslator(button, ref, _session, _openSettings),
    );
  }

  Widget _askSide(BuildContext context) => LookupAskView(
    key: ValueKey(_asks.key),
    conversation: _asks.current!,
    term: _session.subject.short ? _session.subject.term : '',
    offers: askOffersOn(_o),
    device: _asks.device,
    nobody: _asks.device.isNotEmpty && _asks.service.isEmpty,
    saying: _voice.value,
    scroll: _scroll,
    modelOf: (id) => askConfig(_o, id)?.model ?? '',
    onSay: _voice.say,
    onSettings: () =>
        _openSettings(() => showAskSettings(context, service: _asks.service)),
    onOtherModel: _otherModel,
    onKeyless: () => _set((o) => useAskService(o, 'ovh')),
    onOwnKey: () => _openSettings(() => showAskSettings(context, add: true)),
    onWriting: _writing,
    onWho:
        widget.onWho != null &&
            _session.subject.fromBook &&
            _session.subject.short
        ? () => widget.onWho!(_session.subject.term)
        : null,
    onSaveNote: _session.subject.fromBook && _session.subject.short
        ? (answer) => _word.keepNote(answer, context.l10n)
        : null,
  );
}
