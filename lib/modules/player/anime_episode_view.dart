import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart' as riv;
import 'package:go_router/go_router.dart';
import 'package:mangayomi/modules/player/widgets/other_sources.dart';
import 'package:mangayomi/modules/player/widgets/picture_panel.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/app_links/open_files.dart';
import 'package:mangayomi/modules/browse/extension/widgets/update_extension.dart';
import 'package:mangayomi/modules/player/anime_stream_page.dart';
import 'package:mangayomi/modules/player/mixins/anime_player_background_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_player_orientation_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_player_session_mixin.dart';
import 'package:mangayomi/modules/player/player_session.dart';
import 'package:mangayomi/modules/player/providers/anime_player_controller_provider.dart';
import 'package:mangayomi/modules/player/utils/player_lifecycle.dart';
import 'package:mangayomi/modules/player/utils/player_lock.dart';
import 'package:mangayomi/modules/player/utils/picked_copy.dart';
import 'package:mangayomi/modules/player/utils/player_sleep.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/modules/player/utils/server_choice.dart';
import 'package:mangayomi/modules/player/widgets/pin_window_button.dart';
import 'package:mangayomi/modules/player/utils/videos_ahead.dart';
import 'package:mangayomi/modules/player/widgets/player_levels.dart';
import 'package:mangayomi/modules/player/widgets/sound_page.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/modules/reader_common/widgets/chapter_bar_title.dart';
import 'package:mangayomi/modules/reader_common/widgets/chapter_loading.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_app_bar.dart'
    show buildWebViewData;
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/player_state_provider.dart';
import 'package:mangayomi/providers/theme_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/get_video_list.dart';
import 'package:mangayomi/services/now_playing.dart';
import 'package:mangayomi/services/opened_videos.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/services/torrent_server.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';
import 'package:mangayomi/utils/desktop_window.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/system_ui.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class AnimeEpisodeView extends riv.ConsumerStatefulWidget {
  const AnimeEpisodeView({super.key, required this.session, this.kept = false});

  final PlayerSession session;

  final bool kept;

  @override
  riv.ConsumerState<AnimeEpisodeView> createState() => _AnimeEpisodeViewState();
}

int _openPages = 0;

class _AnimeEpisodeViewState extends riv.ConsumerState<AnimeEpisodeView> {
  late Chapter episode =
      VideosAhead.handedTo(widget.session.opened.id!) ?? widget.session.opened;
  List<String> _infoHashList = [];

  Future<VideoList>? _coming;
  bool _arrived = false;

  VideoList? _playing;

  bool desktopFullScreenPlayer = false;
  bool _episodeReplacementInProgress = false;

  bool _continuing = false;
  bool _playerBuilt = false;

  late bool _listLoading = episode.manga.value?.neverLoaded ?? false;

  bool _askingElsewhere = false;

  int? _heightCap;

  @override
  void initState() {
    super.initState();
    if (!widget.kept) {
      _openPages++;
      _continuing = ReaderChapterNavigation.isNavigatingToChapter;
    }
    if (_listLoading) unawaited(_loadList());
    unawaited(_readHeightCap());
    _fromElsewhere();
    if (!_askingElsewhere) _tellWithoutPage();
    WidgetsBinding.instance.addPostFrameCallback((_) => VideosForPage.taken());
  }

  Future<void> _readHeightCap() async {
    if ((settingsRepository.current.mobileDataHeight ?? 0) == 0) {
      _heightCap = 0;
      return;
    }
    final cap = await mobileHeightCap();
    if (mounted) setState(() => _heightCap = cap);
  }

  void _fromElsewhere() {
    final other = pickedTitleFor(episode);
    if (other == null) return;
    if (copyIn(other, episode) case final found?) return _playFrom(found);
    _askingElsewhere = true;
    unawaited(() async {
      try {
        await ref
            .read(
              updateMangaDetailProvider(
                mangaId: other.id!,
                isInit: false,
                showToast: false,
              ).future,
            )
            .timeout(const Duration(seconds: 8));
      } catch (e) {
        AppLogger.log('[player] the other source did not answer: $e');
      }
      if (!mounted) return;
      setState(() {
        if (copyIn(other, episode) case final found?) _playFrom(found);
        _askingElsewhere = false;
      });
      _tellWithoutPage();
    }());
  }

  void _playFrom(Chapter found) {
    final newer =
        (found.lastPageRead ?? '').isNotEmpty &&
        (found.updatedAt ?? 0) >= (episode.updatedAt ?? 0);
    if (!newer && (episode.lastPageRead ?? '').isNotEmpty) {
      AnimePlayerSessionMixin.startsAt = (found.id!, keptPlaceOf(episode));
    }
    episode = VideosAhead.handedTo(found.id!) ?? found;
  }

  void _tellWithoutPage() {
    if (!widget.kept) return;
    void failed(String said) => widget.session.failed(
      said,
      retry: () => ref.invalidate(getVideoListProvider(episode: episode)),
    );
    ref.listenManual(getVideoListProvider(episode: episode), (_, videos) {
      if (!widget.kept || videos.isLoading) return;
      switch (videos) {
        case riv.AsyncError(:final error):
          failed(failureInWords(error));
        case riv.AsyncData(:final value) when value.$1.isEmpty:
          failed(context.l10n.video_list_empty);
        default:
      }
    });
  }

  @override
  void didUpdateWidget(AnimeEpisodeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.kept == oldWidget.kept) return;
    if (!widget.kept) {
      _openPages++;
      return;
    }
    _openPages--;
    if (isDesktop && desktopFullScreenPlayer) {
      desktopFullScreenPlayer = false;
      DesktopWindow.app.isFullScreen = false;
    }
  }

  Future<void> _loadList() async {
    try {
      await ref
          .read(
            updateMangaDetailProvider(
              mangaId: episode.mangaId,
              isInit: true,
              showToast: false,
            ).future,
          )
          .timeout(const Duration(seconds: 8));
    } catch (e) {
      AppLogger.log('[player] the other episodes did not load: $e');
    }
    if (!mounted) return;
    setState(() {
      episode.name = chapterRepository.resolveForReading(episode).name;
      episode.manga.loadSync();
      _listLoading = false;
    });
  }

  @override
  void dispose() {
    final kept = widget.kept;
    final switching =
        !kept &&
        (ReaderChapterNavigation.consume() || _episodeReplacementInProgress);
    if (shouldExitDesktopFullscreenOnDispose(
      isDesktop: isDesktop,
      isFullscreen: desktopFullScreenPlayer,
      isEpisodeReplacement: switching,
    )) {
      DesktopWindow.app.isFullScreen = false;
    }
    if (!kept) _openPages--;
    if (switching) {
      MTorrentServer.handOver(_infoHashList);
    } else {
      for (var infoHash in _infoHashList) {
        MTorrentServer().removeTorrent(infoHash);
      }
      if (_openPages == 0) MTorrentServer().settleHandOver(const []);
    }
    if (!_arrived) {
      unawaited(
        _coming?.then(
          (videos) => letGoOfTorrents(videos.$3, playerOpen: _openPages > 0),
          onError: (_) {},
        ),
      );
    }
    if (!switching) {
      if (!kept) restoreSystemUI();
      SeriesPicks.ofSource(episode.mangaId).heldServer = null;
      // Listeners may not rebuild during dispose
      scheduleMicrotask(() {
        playerSleep.set(null);
        if (kept) return;
        playerLocked.value = false;
        unpinWindow();
      });
    }
    if (_continuing && !_playerBuilt && !switching && !isDesktop) {
      releaseHandedOverOrientation();
      PlayerLevels.releaseHandedOver();
      NowPlaying.endVideo();
    }
    super.dispose();
  }

  bool? get _saidSound {
    final file = episode.manga.value?.isLocalArchive ?? false
        ? episode.archivePath
        : null;
    return saidToBeSound(episode, address: file, isLocal: true);
  }

  bool get _sound => !isTv && (_saidSound ?? false);

  Widget _buildLoading() {
    if (widget.kept) return const SizedBox.shrink();
    if (_sound) {
      setPlayerSystemUI(sound: true);
      final afresh =
          AnimePlayerSessionMixin.startsOver == episode.id ||
          settingsRepository.current.incognitoMode!;
      return SoundPageOpening(
        episode: episode,
        place: afresh ? Duration.zero : keptPlaceOf(episode),
        onBack: _leave,
      );
    }
    return _stateScaffold(
      Theme(
        data: ref.read(darkThemeProvider),
        child: Builder(
          builder: (context) => ChapterLoading(
            episode,
            label: _saidSound == false
                ? context.l10n.player_finding_video
                : context.l10n.loading,
          ),
        ),
      ),
      onImage: true,
    );
  }

  void _leave() {
    restoreSystemUI();
    Navigator.pop(context);
  }

  Widget _stateScaffold(Widget body, {bool onImage = false}) {
    if (widget.kept) return const SizedBox.shrink();
    setPlayerSystemUI(sound: _sound);
    return Scaffold(
      backgroundColor: onImage ? Colors.black : context.shiori.color.ink0,
      extendBodyBehindAppBar: onImage,
      appBar: AppBar(
        backgroundColor: onImage ? Colors.transparent : null,
        titleSpacing: 0,
        centerTitle: false,
        title: ChapterBarTitle(chapter: episode, onImage: onImage),
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          color: onImage ? Colors.white : null,
          autofocus: isTv,
          icon: const BackButtonIcon(),
          onPressed: _leave,
        ),
      ),
      body: body,
    );
  }

  Widget? _updateAction() {
    final manga = episode.manga.value;
    if (manga == null || (manga.isLocalArchive ?? false)) return null;
    return updateSourceAction(
      sourceOf(manga),
      onUpdated: () {
        if (mounted) ref.invalidate(getVideoListProvider(episode: episode));
      },
    );
  }

  Widget? _otherSources() => !hasOtherSources(episode)
      ? null
      : Builder(
          builder: (context) => ShioriButton.quiet(
            label: context.l10n.release_other_sources,
            icon: Symbols.travel_explore_rounded,
            onPressed: () => unawaited(
              showPicturePanel(
                context,
                room: ValueNotifier(PanelRoom.zero),
                child: OtherSources(
                  episode: episode,
                  failed: true,
                  at: () => keptPlaceOf(episode),
                  onOpen: (next) {
                    ReaderChapterNavigation.markNavigatingToChapter();
                    unawaited(
                      pushReplacementMangaReaderView(
                        context: this.context,
                        chapter: next,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );

  VoidCallback? get _openWebView {
    if (episode.manga.value?.isLocalArchive ?? true) return null;
    final data = buildWebViewData(episode);
    if (data == null) return null;
    return () async {
      await context.push("/mangawebview", extra: data);
      if (mounted) ref.invalidate(getVideoListProvider(episode: episode));
    };
  }

  @override
  Widget build(BuildContext context) {
    if (_askingElsewhere) return _buildLoading();
    final defaultSubtitleLang = ref.watch(defaultSubtitleLangStateProvider);
    final serversData = ref.watch(getVideoListProvider(episode: episode));
    final coming = ref.read(getVideoListProvider(episode: episode).future);
    _coming = coming..ignore();
    final dark = ref.watch(darkThemeProvider);
    return serversData.when(
      skipError: _playing != null,
      data: (data) {
        final (videos, isLocal, infoHashList, mpvDirectory) = data.$1.isEmpty
            ? _playing ?? data
            : data;
        _arrived = true;
        _infoHashList = infoHashList;
        MTorrentServer().settleHandOver(infoHashList);
        if (videos.isEmpty) {
          if (serversData.isLoading) return _buildLoading();
          final openWebView = _openWebView;
          return _stateScaffold(
            ErrorState(
              message: context.l10n.video_list_empty,
              action: _updateAction(),
              autofocusRetry: false,
              more: _otherSources(),
              onRetry: () =>
                  ref.invalidate(getVideoListProvider(episode: episode)),
              secondaryLabel: openWebView == null ? null : context.l10n.webview,
              secondaryIcon: Symbols.public_rounded,
              onSecondary: openWebView,
            ),
          );
        }

        if (!isLocal && (_listLoading || _heightCap == null)) {
          return _buildLoading();
        }

        _playerBuilt = true;
        _playing = (videos, isLocal, infoHashList, mpvDirectory);
        final page = AnimeStreamPage(
          session: widget.session,
          kept: widget.kept,
          defaultSubtitle: completeLanguageNameEnglish(
            defaultSubtitleLang.toLanguageTag(),
          ),
          episode: episode,
          videos: videos,
          isLocal: isLocal,
          isTorrent: infoHashList.isNotEmpty,
          desktopFullScreenPlayer: (value) {
            desktopFullScreenPlayer = value;
          },
          onEpisodeReplacement: () {
            _episodeReplacementInProgress = true;
          },
          onEpisodeChanged: (next) => setState(() => episode = next),
          continuing: _continuing,
          heightCap: _heightCap ?? 0,
          mpvDirectory: mpvDirectory,
        );
        return Theme(data: dark, child: page);
      },
      error: (error, stackTrace) {
        if (serversData.isRefreshing || serversData.isReloading) {
          return _buildLoading();
        }
        if (error is OpenedVideoGone) {
          return _stateScaffold(
            ErrorState(
              message: '$error',
              secondaryLabel: context.l10n.open_video_files,
              secondaryIcon: Symbols.folder_open_rounded,
              onSecondary: () => pickAndOpenFiles(
                context,
                ref,
                videosOnly: true,
                replacing: true,
              ),
            ),
          );
        }
        final openWebView = _openWebView;
        return _stateScaffold(
          ErrorState(
            autofocusRetry: false,
            who: episode.manga.value?.source,
            detail: error,
            action: _updateAction(),
            onRetry: () =>
                ref.invalidate(getVideoListProvider(episode: episode)),
            secondaryLabel: openWebView == null ? null : context.l10n.webview,
            secondaryIcon: Symbols.public_rounded,
            onSecondary: openWebView,
            more: _otherSources(),
          ),
        );
      },
      loading: () {
        return _buildLoading();
      },
    );
  }
}
