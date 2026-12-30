import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/migration/services/mass_migration_match.dart';
import 'package:mangayomi/modules/migration/services/source_matches.dart';
import 'package:mangayomi/modules/migration/widgets/mass_migration_widgets.dart';
import 'package:mangayomi/modules/player/mixins/anime_player_session_mixin.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/modules/player/widgets/picture_panel.dart';
import 'package:mangayomi/modules/player/widgets/show_picker.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/discovery/title_match.dart';
import 'package:mangayomi/services/same_chapter.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/utils/utils.dart' show getSource;
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

bool hasOtherSources(Chapter episode) {
  final manga = episode.manga.value;
  return manga != null &&
      manga.itemType == ItemType.anime &&
      !(manga.isLocalArchive ?? false);
}

Manga homeTitle(Manga manga) {
  final opened = mangaRepository.findById(manga.id!) ?? manga;
  final picked = SeriesPicks.homeOf(opened.id);
  return mangaRepository.stoodFor(opened) ??
      (picked == null ? null : mangaRepository.findById(picked)) ??
      opened;
}

class OtherSources extends ConsumerStatefulWidget {
  const OtherSources({
    super.key,
    required this.episode,
    required this.failed,
    required this.at,
    required this.onOpen,
  });

  final Chapter episode;

  final bool failed;

  final Duration Function() at;
  final void Function(Chapter episode) onOpen;

  @override
  ConsumerState<OtherSources> createState() => _OtherSourcesState();
}

class _OtherSourcesState extends ConsumerState<OtherSources> {
  late final Manga _playing = widget.episode.manga.value!;
  late final Manga _home = homeTitle(_playing);

  late final _sources = otherSourcesOf(ref, _home);
  late final _search = SourceMatches(
    ref: ref,
    manga: _home,
    sources: [
      for (final source in _sources)
        if (!_plays(source)) source,
    ],
  );

  Object? _opening;

  Source? _from;
  AsyncValue<List<MManga>> _titles = const AsyncLoading();
  String? _typed;
  int _round = 0;

  final _lacking = <String?>{};
  final _name = TextEditingController();
  final _focus = FocusNode();

  bool get _elsewhere => _playing.id != _home.id;
  bool _plays(Source source) => _elsewhere && source.id == _playing.sourceId;

  @override
  void initState() {
    super.initState();
    _search
      ..search()
      ..addListener(() => setState(() {}));
  }

  late final _listing = Listing.of(_playing);
  Chapter? _episodeIn(Listing there) =>
      there.same(widget.episode, _listing).firstOrNull;

  SourceMatch? _matchAt(Source source) =>
      _search.found.where((m) => m.source.id == source.id).firstOrNull;

  final _having = <SourceMatch, bool>{};
  bool _has(SourceMatch match) => _having[match] ??=
      match.sure &&
      _episodeIn(
            Listing(
              match.title.name ?? '',
              kind: _home.itemType,
              genres: [...?match.detail?.genre, ...?match.title.genre],
              [
                for (final c in match.detail?.chapters ?? const [])
                  Chapter(
                    mangaId: null,
                    name: c.name ?? '',
                    scanlator: c.scanlator ?? '',
                    number: c.number,
                    isExtra: c.extra,
                  ),
              ],
            ),
          ) !=
          null;

  @override
  void dispose() {
    _search.dispose();
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _open(
    Object row,
    Future<Manga> Function() stored, {
    Source? from,
  }) async {
    if (_opening != null) return;
    setState(() => _opening = row);
    try {
      final title = await stored();
      final picks = SeriesPicks.of(_home.id);
      if (from == null) picks.elsewhere = null;
      final episode = _episodeIn(
        Listing.of(title, await chaptersNow(ref, title.id!)),
      );
      if (!mounted) return;
      if (!(ModalRoute.of(context)?.isCurrent ?? false)) {
        return setState(() => _opening = null);
      }
      final keep = from != null && (episode != null || !_plays(from));
      if (keep) await SeriesPicks.standIn(title.id!, _home.id);
      if (!mounted) return;
      if (episode != null) {
        if (from != null) picks.elsewhere = title.id;
        AnimePlayerSessionMixin.startsAt = (episode.id!, widget.at());
        Navigator.pop(context);
        widget.onOpen(episode);
        return;
      }
      if (row is MManga) {
        _lacking.add(row.link);
      } else {
        botToast(context.l10n.release_not_there);
      }
      if (keep) _search.retry(from);
    } catch (error) {
      if (mounted) botToast(failureInWords(error));
    }
    if (mounted) setState(() => _opening = null);
  }

  void _choose(Source source) {
    if (_opening != null) return;
    final match = _matchAt(source);
    setState(() {
      _from = source;
      _typed = null;
      _name.text = match?.query ?? _home.name ?? '';
      _titles = AsyncData(match?.results ?? const []);
    });
    final asked =
        match?.query != null ||
        _search.nothing.any((other) => other.id == source.id);
    if (!asked) unawaited(_find());
  }

  void _toSources() => setState(() {
    _round++;
    _from = null;
  });

  Future<void> _find() async {
    final source = _from!, typed = _typed, round = ++_round;
    setState(() => _titles = const AsyncLoading());
    final found = await AsyncValue.guard(
      () => findBestMassMigrationMatch(
        ref: ref,
        manga: _home,
        destinationSource: source,
        typed: typed,
      ),
    );
    if (!mounted || round != _round) return;
    setState(() {
      _titles = found.whenData((result) => result.candidates);
      if (found.value?.usedQuery case final query? when !_focus.hasFocus) {
        _name.text = query;
      }
    });
  }

  Future<void> _forget(Source source, Manga picked) async {
    await SeriesPicks.standIn(picked.id!, null);
    if (!mounted) return;
    _search.retry(source);
    _toSources();
  }

  Widget _picker(Source source) {
    final match = _matchAt(source);
    final picked = match?.picked;
    final taken = _plays(source)
        ? _playing.link
        : match != null && match.sure
        ? match.title.link
        : null;
    return ShowPicker<MManga>(
      site: source.name ?? '',
      name: _name,
      focus: _focus,
      shows: _titles,
      rowOf: (title) {
        final chosen = title.link != null && title.link == taken;
        return ShowRow(
          title: title.name ?? '',
          about:
              _lacking.contains(title.link) ||
                  chosen && match != null && !_has(match)
              ? _lacks(context)
              : '',
          cover: (height) => MassMigrationCover(
            remoteItem: title,
            source: source,
            width: height * coverAspect,
            height: height,
          ),
          chosen: chosen,
          busy: _opening == title,
          onTap: chosen && _plays(source)
              ? _toSources
              : () => unawaited(
                  _open(title, () => storeFound(source, title), from: source),
                ),
        );
      },
      onSearch: (text) {
        final typed = text.trim();
        _typed = typed.isEmpty ? null : typed;
        unawaited(_find());
      },
      onRetry: _find,
      onBack: _toSources,
      onSearchAgain: picked == null
          ? null
          : () => unawaited(_forget(source, picked)),
    );
  }

  late final String? _number = switch (ChapterRecognition()
      .seasonAndNumberOf(_playing.name ?? '', widget.episode)
      .$2) {
    null => null,
    final number when number == number.roundToDouble() => '${number.round()}',
    final number => '$number',
  };

  String _lacks(BuildContext context) => switch (_number) {
    null => context.l10n.release_not_there,
    final number => context.l10n.change_lacks_episode(number),
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (_from case final source?) return _picker(source);
    return PicturePanel(
      title: l10n.release_other_sources,
      children: [
        if (_elsewhere)
          ShioriListRow(
            leading: MassMigrationSourceIcon(
              source: getSource(
                _home.lang ?? '',
                _home.source ?? '',
                _home.sourceId,
                installedOnly: true,
              ),
            ),
            title: l10n.back_to_source(_home.source ?? ''),
            titleMaxLines: 2,
            trailing: _opening == 0
                ? const ShioriLoading.inline()
                : const Icon(Symbols.undo_rounded),
            onTap: () => unawaited(_open(0, () async => _home)),
          ),
        for (final source in _sources) _row(context, source),
        if (_sources.isEmpty)
          Padding(
            padding: const EdgeInsets.all(ShioriSpace.s16),
            child: Text(
              l10n.no_other_source_installed,
              style: context.shiori.text.meta,
            ),
          ),
      ],
    );
  }

  Widget _row(BuildContext context, Source source) {
    final l10n = context.l10n;
    bool same(Source other) => other.id == source.id;
    final playing = _plays(source);
    final match = _matchAt(source);
    final sure = match != null && match.sure;
    final there = match != null && _has(match);
    final looking = _search.searching.any(same);
    final silent = _search.failed.any((f) => same(f.$1));
    final name = playing
        ? _playing.name
        : sure
        ? match.title.name
        : null;
    void choose() => _choose(source);
    return ShioriListRow(
      key: ValueKey(source.id),
      leading: MassMigrationSourceIcon(source: source),
      title: source.name ?? '',
      titleMaxLines: 2,
      subtitle: playing
          ? widget.failed
                ? l10n.player_video_failed
                : l10n.source_playing_now
          : looking
          ? l10n.release_looking
          : silent
          ? l10n.source_no_answer
          : there
          ? _number == null
                ? l10n.release_there
                : l10n.source_has_episode(_number)
          : sure
          ? _lacks(context)
          : l10n.source_not_there,
      detail:
          name == null ||
              normalizeTitle(name) == normalizeTitle(_home.name ?? '')
          ? null
          : name,
      dimmed: !playing && !looking && !silent && !there,
      trailing: looking || _opening == source.id
          ? const ShioriLoading.inline()
          : playing
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!widget.failed) const Icon(Symbols.check_rounded),
                const ShioriRowArrow(),
              ],
            )
          : silent
          ? ShioriButton.quiet(
              label: l10n.retry,
              onPressed: () => _search.retry(source),
            )
          : there
          ? const Icon(Symbols.play_arrow_rounded)
          : ShioriButton.quiet(label: l10n.choose, onPressed: choose),
      onTap: looking
          ? null
          : there
          ? () => unawaited(_open(source.id!, match.store, from: source))
          : choose,
      onLongPress: looking ? null : choose,
      onSecondaryTap: looking ? null : choose,
    );
  }
}
