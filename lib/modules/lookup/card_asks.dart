import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/lookup/ask_answerers.dart';
import 'package:mangayomi/modules/lookup/ask_conversation.dart';
import 'package:mangayomi/modules/lookup/ask_models.dart';
import 'package:mangayomi/modules/lookup/ask_services.dart';
import 'package:mangayomi/modules/lookup/lookup_keys.dart';
import 'package:mangayomi/modules/lookup/lookup_session.dart';
import 'package:mangayomi/modules/lookup/model_ratings_file.dart';
import 'package:mangayomi/modules/lookup/translate_language.dart';
import 'package:mangayomi/modules/lookup/wiktionary.dart';
import 'package:material_ui/material_ui.dart';

Future<AskRoute> askRoute(
  BookReaderOptions Function() options, {
  required String Function() language,
  required bool Function() long,
}) async {
  await LookupKeys.load();
  unawaited(loadModelRatings());
  final device = await deviceModelState();
  final o = options();
  return AskRoute(
    online: askServiceId(o) == deviceService ? null : askConfig(o),
    device: device,
    language: language(),
    long: long(),
    standIn: o.askDeviceStandIn,
  );
}

String? askLanguageOfBook(String tag, String appLanguage) {
  final book = bookLanguage(tag);
  if (book.isEmpty || book == baseLanguage(appLanguage)) return null;
  if (book != 'zh') return book;
  return isTraditionalChinese(tag) ? 'zh-Hant' : 'zh-Hans';
}

String askLanguage(BookReaderOptions o, String tag, String appLanguage) =>
    (o.askInBookFor[bookLanguage(tag)] ?? o.askInBook)
    ? askLanguageOfBook(tag, appLanguage) ?? appLanguage
    : appLanguage;

bool askTell(ProviderContainer container, String id) {
  final options = container.read(bookReaderOptionsProvider);
  if (options.askTold.contains(id)) return false;
  container
      .read(bookReaderOptionsProvider.notifier)
      .set((o) => o.askTold = [...o.askTold, id]);
  return true;
}

void keepTried(
  ProviderContainer container,
  AiConfig asked,
  AiFailure? failure,
  Duration? took,
) {
  final known = container.read(bookReaderOptionsProvider).askTried;
  if (tried(known, asked, failure, took: took) case final now?) {
    container
        .read(bookReaderOptionsProvider.notifier)
        .set((o) => o.askTried = now);
  }
}

class CardAsks extends ChangeNotifier {
  CardAsks(this._ref, this._session, {required this.appLocale})
    : _container = ProviderScope.containerOf(_ref.context, listen: false);

  final WidgetRef _ref;
  final LookupSession _session;

  final ProviderContainer _container;

  final Locale Function() appLocale;

  final _asks = <String, AskConversation>{};

  String device = '';

  bool _gone = false;

  bool get closed => _gone;

  BookReaderOptions get _o => _ref.read(bookReaderOptionsProvider);

  void _set(void Function(BookReaderOptions o) change) =>
      _ref.read(bookReaderOptionsProvider.notifier).set(change);

  @override
  void dispose() {
    _gone = true;
    close();
    super.dispose();
  }

  void close() {
    for (final c in _asks.values) {
      c.dispose();
    }
    _asks.clear();
  }

  String get key =>
      '${_session.subject.term}\u0000${_session.subject.sentence}';

  AskConversation? get current => _asks[key];

  void open() {
    unawaited(
      deviceModelState().then((state) {
        if (_gone || state == device) return;
        device = state;
        notifyListeners();
      }),
    );
    if (current case final ask?) {
      if (!ask.waiting) askFailed();
      return;
    }
    final (s, l, o) = (_session.subject, _session.lookup, _o);
    final subject = AskSubject(
      selection: s.text,
      sentence: s.sentence,
      at: s.sentenceAt,
      paragraph: s.sentence.isEmpty && !(s.fromBook && s.term == l.term)
          ? ''
          : l.paragraph,
      title: l.book.title,
      author: l.author,
    );
    final ask = _asks[key] = AskConversation(
      subject,
      turns: keptTurns(_keptAs(subject)),
      route: _route,
      device: askDeviceModel,
      tell: (id) => askTell(_container, id),
      learn: (asked, failure, took) =>
          keepTried(_container, asked, failure, took),
    );
    if (ask.turns.isEmpty && o.askAtOnce) ask.ask(AskKind.meaning);
  }

  String _keptAs(AskSubject subject) =>
      '${subject.context} $language ${_o.askLong}';

  void askAnew() {
    if (current case final ask?) {
      keepTurns(_keptAs(ask.subject), ask.turns);
      ask.askAnew();
    }
  }

  void askFailed() {
    if (current case final ask?
        when !ask.running &&
            (ask.turns.lastOrNull?.answer.isEmpty ?? false) &&
            ask.turns.last.failure?.kind != 'stopped') {
      ask.retry();
    }
  }

  Future<AskRoute> _route() =>
      askRoute(() => _o, language: () => language, long: () => _o.askLong);

  String get service => switch (askServiceId(_o)) {
    '' => device == 'available' ? deviceService : '',
    final id => id,
  };

  Object get answerer {
    final o = _o;
    final c = askConfig(o);
    return (service, c?.url, c?.model, c?.key, language, o.askLong);
  }

  String get appLanguage => languageCodeOf(appLocale());

  String? get languageOfBook =>
      askLanguageOfBook(_session.lookup.lang, appLanguage);

  bool get answersInBook =>
      languageOfBook != null &&
      (_o.askInBookFor[bookLanguage(_session.lookup.lang)] ?? _o.askInBook);

  String get language => askLanguage(_o, _session.lookup.lang, appLanguage);

  void answerInBook(bool inBook) {
    if (inBook == answersInBook) return;
    final book = bookLanguage(_session.lookup.lang);
    _set((o) => o.askInBookFor = {...o.askInBookFor, book: inBook});
    notifyListeners();
    askAnew();
  }
}
