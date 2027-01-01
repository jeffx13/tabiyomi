import 'dart:async';
import 'dart:ui' as ui;

import 'package:mangayomi/modules/widgets/locked_row.dart';
import 'package:mangayomi/modules/title/detail_overflow_actions.dart';
import 'package:mangayomi/modules/title/widgets/catch_up_line.dart';
import 'package:mangayomi/modules/title/widgets/chapter_list_head.dart';
import 'package:mangayomi/modules/title/add_to_library.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/library/widgets/category_selection_dialog.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:mangayomi/modules/title/audio_length.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/modules/title/mark_read_offer.dart';
import 'package:mangayomi/modules/title/providers/isar_providers.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';
import 'package:mangayomi/modules/title/tv/widgets/tv_detail_episodes_panel.dart';
import 'package:mangayomi/modules/title/tv/widgets/tv_detail_left_info.dart';
import 'package:mangayomi/modules/title/tv/widgets/tv_detail_top_bar.dart';
import 'package:mangayomi/modules/title/widgets/source_trouble.dart';
import 'package:mangayomi/modules/title/widgets/tracking_menu.dart';
import 'package:mangayomi/modules/title/widgets/unlisted_chapters.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/chapter_downloads_provider.dart';
import 'package:mangayomi/providers/downloaded_only_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/show_info_provider.dart';
import 'package:mangayomi/providers/tracker_links.dart';
import 'package:mangayomi/services/trackers/source_links.dart';
import 'package:mangayomi/modules/library/widgets/library_dialogs.dart';
import 'package:mangayomi/services/local_books/audio_title.dart';
import 'package:mangayomi/services/sourceless_titles.dart';
import 'package:mangayomi/services/update_errors_provider.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/providers/incognito_mode_state_provider.dart';
import 'package:mangayomi/services/reader/next_chapter.dart';

class TvAnimeDetailView extends ConsumerStatefulWidget {
  const TvAnimeDetailView({super.key, required this.manga});

  final Manga manga;

  @override
  ConsumerState<TvAnimeDetailView> createState() => _TvAnimeDetailViewState();
}

class _TvAnimeDetailViewState extends ConsumerState<TvAnimeDetailView> {
  static const _actionCount = 8;
  late final List<FocusNode> _actionFocus;
  final _rootFocus = FocusNode(debugLabel: 'tvDetailRoot');
  final _topBarFocus = FocusNode(debugLabel: 'tvDetailTopBar');
  final _troubleFocus = FocusNode(debugLabel: 'tvDetailTrouble');
  int _lastAction = 0;

  int? _linksAt = -1;
  bool _refreshing = false;
  bool _installing = false;

  @override
  void initState() {
    super.initState();
    _actionFocus = List.generate(
      _actionCount,
      (i) => FocusNode(debugLabel: 'tvDetailAction$i'),
    );
    for (var i = 0; i < _actionFocus.length; i++) {
      final node = _actionFocus[i];
      node.addListener(() {
        if (node.hasFocus) _lastAction = i;
      });
    }
  }

  @override
  void dispose() {
    for (final node in _actionFocus) {
      node.dispose();
    }
    _rootFocus.dispose();
    _topBarFocus.dispose();
    _troubleFocus.dispose();
    super.dispose();
  }

  // Some Fire TV remotes send goBack as a key
  KeyEventResult _onKeyBack(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent) {
      final k = event.logicalKey;
      if (k == LogicalKeyboardKey.goBack ||
          k == LogicalKeyboardKey.escape ||
          k == LogicalKeyboardKey.browserBack ||
          k == LogicalKeyboardKey.gameButtonB) {
        Navigator.maybePop(context);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await ref.read(
        updateMangaDetailProvider(mangaId: manga.id, isInit: false).future,
      );
    } catch (_) {}
    if (mounted) setState(() => _refreshing = false);
  }

  Future<void> _install(Source source) async {
    if (_installing) return;
    setState(() => _installing = true);
    final failed = await installSources([
      source,
    ], androidProxyServer: ref.read(androidProxyServerStateProvider));
    for (final (_, error, stack) in failed) {
      toastError(error, stack: stack, source: 'install missing sources');
    }
    if (!mounted) return;
    setState(() => _installing = false);
    if (failed.isEmpty) await _refresh();
  }

  Manga get manga => widget.manga;

  @override
  Widget build(BuildContext context) {
    if (ref.watch(downloadedOnlyStateProvider)) {
      ref.watch(downloadedChapterIdsProvider);
    }
    final change = ref.watch(chapterChangesProvider(mangaId: manga.id!)).value;
    if (change != _linksAt) {
      _linksAt = change;
      manga.chapters.loadSync();
    }
    ref.watchLocks(manga);
    final episodes = manga.getSortedFilteredChapters();
    final next =
        resumeTargetFor(
          manga,
          incognito: ref.watch(incognitoModeStateProvider),
        ) ??
        firstUnreadChapterFor(manga);
    final resume = next == null ? null : openableAt(manga, next) ?? next;
    final locked = hasUnread(manga)
        ? lockedNextOf(manga, incognito: ref.watch(incognitoModeStateProvider))
        : null;
    final counted = withoutTrailers(episodes);
    final watched = counted.where((c) => c.isRead ?? false).length;
    final cover = resolveCoverImage(manga, ref);
    final web = ref.watch(episodeMatchProvider(manga.id!));
    final byNumber = ref.watch(
      chapterNumberDisplayProvider.select((ids) => ids.contains(manga.id)),
    );
    final bg = context.shiori.color.ink0;
    final l10n = context.l10n;
    final missing = lacksSource(manga);
    final offer = missing ? offeredSourceOf(manga) : null;
    final trouble = missing ? null : ref.watch(titleTroubleProvider(manga.id!));
    final length = isAudioTitle(manga)
        ? audioTitleLength(l10n, manga.chapters)
        : l10n.n_episodes(counted.length);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Current route only, or rebuilds steal focus from the one on top
      final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
      if (mounted && isCurrent && !_rootFocus.hasFocus && !messageHasFocus()) {
        _actionFocus[_lastAction].requestFocus();
      }
    });

    return Focus(
      focusNode: _rootFocus,
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKeyBack,
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: Image(image: cover, fit: BoxFit.cover),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: AlignmentDirectional.centerStart,
                  end: AlignmentDirectional.centerEnd,
                  colors: [
                    bg,
                    bg.withValues(alpha: 0.9),
                    bg.withValues(alpha: 0.82),
                  ],
                  stops: const [0.0, 0.5, 1.0],
                ),
              ),
            ),
            SafeArea(
              child: Column(
                children: [
                  TvDetailTopBar(
                    topBarFocus: _topBarFocus,
                    refreshing: _refreshing,
                    onBack: () => Navigator.maybePop(context),
                    onRefresh: _refresh,
                    onDown: () => _actionFocus[_lastAction].requestFocus(),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(48, 0, 48, 48),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: TvDetailLeftInfo(
                              manga: manga,
                              cover: cover,
                              length: length,
                              watched: watched,
                              resume: resume,
                              locked: locked,
                              actionFocus: _actionFocus,
                              trouble: trouble == null
                                  ? null
                                  : SourceTroubleLine(
                                      manga: manga,
                                      trouble: trouble,
                                      focusNode: _troubleFocus,
                                      onTap: () => showSourceTrouble(
                                        context,
                                        ref,
                                        manga,
                                        trouble,
                                        onRetry: _refresh,
                                      ),
                                    ),
                              install: offer == null
                                  ? null
                                  : (
                                      label: _installing
                                          ? l10n.sourceless_installing
                                          : l10n.install_named(
                                              offer.name ?? '',
                                            ),
                                      onPressed: () => _install(offer),
                                    ),
                              onPlay: () {
                                if (resume == null) return;
                                pushMangaReaderView(
                                  context: context,
                                  chapter: resume,
                                );
                              },
                              onToggleLibrary: _toggleLibrary,
                              onCategories: _setCategories,
                              onTracking: _openTracking,
                              onBrowser: _openInBrowser,
                              onRelated: () =>
                                  context.push('/related', extra: manga.id),
                              onMigrate: () => changeSourceOf(context, manga),
                              onMarkAll: hasUnread(manga)
                                  ? () => markAllRead(context, manga)
                                  : null,
                              onExitUp: () =>
                                  (trouble == null
                                          ? _topBarFocus
                                          : _troubleFocus)
                                      .requestFocus(),
                            ),
                          ),
                          Expanded(
                            child: TvDetailEpisodesPanel(
                              heading: length,
                              underHeading: missing
                                  ? null
                                  : Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        UnlistedChaptersLine(manga: manga),
                                        CatchUpLine(manga: manga),
                                      ],
                                    ),
                              title: manga.name ?? '',
                              episodes: episodes,
                              ascending: ref
                                  .watch(
                                    sortChapterStateProvider(
                                      mangaId: manga.id!,
                                    ),
                                  )
                                  .reverse!,
                              resumeId: resume?.id,
                              loading: _refreshing && episodes.isEmpty,
                              onClearFilters:
                                  episodes.isEmpty && manga.chapters.isNotEmpty
                                  ? () => setState(
                                      () => clearChapterFilters(ref, manga),
                                    )
                                  : null,
                              onExitLeft: () =>
                                  _actionFocus[_lastAction].requestFocus(),
                              filler: ref
                                  .watch(chapterFactsProvider(manga.id!))
                                  .filler,
                              onOpen: (c) => pushMangaReaderView(
                                context: context,
                                chapter: c,
                              ),
                              nameOf: (c) => chapterDisplayName(
                                c,
                                manga,
                                l10n,
                                byNumber: byNumber,
                                web: web?.byChapter[c.id],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleLibrary() async {
    final model = manga;
    if (model.favorite ?? false) {
      final gone = await removeTitle(context, model) && model.isImported;
      if (gone && mounted && context.canPop()) context.pop();
      return;
    }
    await addToLibraryFlow(context, ref, model);
    if (mounted) setState(() {});
  }

  Future<void> _setCategories() async {
    final model = manga;
    final held = model.favorite ?? false;
    await showCategorySelectionDialog(
      context: context,
      ref: ref,
      itemType: model.itemType,
      singleManga: model,
    );
    if (mounted && !held && (model.favorite ?? false)) _linkFound(model);
  }

  void _linkFound(Manga model) {
    final container = ProviderScope.containerOf(context, listen: false);
    unawaited(
      ref
          .read(trackerLinksProvider)
          .linkFound(
            model,
            offer: (link) => markReadOffer(container, model, link),
          )
          .then((_) => linkBySourceIds([model])),
    );
  }

  void _openTracking() {
    final entries = trackRepository.getAllPreferences();
    if (entries.isEmpty) {
      context.push('/track');
      return;
    }
    openTrackingMenu(context: context, manga: manga, entries: entries);
  }

  void _openInBrowser() {
    final source = sourceOf(manga);
    if (source == null || manga.link == null) return;
    context.push(
      '/mangawebview',
      extra: {
        'url': manga.link!.atSite(source.baseUrl),
        'sourceId': source.id.toString(),
        'title': manga.name!,
      },
    );
  }
}
