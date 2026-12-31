import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/reader_common/widgets/btn_chapter_list_dialog.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/modules/novel_reader/novel_place_offer.dart';
import 'package:mangayomi/modules/reader_common/widgets/other_place_offer.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/downloads/download_ahead.dart';
import 'package:mangayomi/modules/novel_reader/novel_pages.dart';
import 'package:mangayomi/modules/novel_reader/novel_place.dart';
import 'package:mangayomi/modules/reader_common/novel_reader_controller_provider.dart';
import 'package:mangayomi/modules/novel_reader/novel_straight_on.dart';
import 'package:mangayomi/modules/novel_reader/novel_voice.dart';
import 'package:mangayomi/modules/novel_reader/utils/chapter_page.dart';
import 'package:mangayomi/modules/novel_reader/widgets/novel_bottom_bar.dart';
import 'package:mangayomi/modules/novel_reader/widgets/novel_progress_banner.dart';
import 'package:mangayomi/modules/novel_reader/widgets/novel_settings_tabs.dart';
import 'package:mangayomi/modules/novel_reader/widgets/novel_tap_zones.dart';
import 'package:mangayomi/modules/novel_reader/widgets/novel_text_area.dart';
import 'package:mangayomi/modules/novel_reader/widgets/novel_unread_page.dart';
import 'package:mangayomi/modules/read_aloud/novel_tts_service.dart';
import 'package:mangayomi/modules/read_aloud/tts_player_bar.dart';
import 'package:mangayomi/modules/reader_common/key_bindings.dart';
import 'package:mangayomi/modules/reader_common/missing_chapters_warning.dart';
import 'package:mangayomi/modules/reader_common/mixins/reader_auto_scroll.dart';
import 'package:mangayomi/modules/reader_common/mixins/reader_gestures.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/modules/reader_common/widgets/auto_scroll_button.dart';
import 'package:mangayomi/modules/reader_common/widgets/chapter_transition_page.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_app_bar.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_interactive_region.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/discord_rpc.dart';
import 'package:mangayomi/services/download_manager/delete_after_reading.dart';
import 'package:mangayomi/services/get_html_content.dart';
import 'package:mangayomi/services/keep_awake.dart';
import 'package:mangayomi/src/rust/api/epub.dart';
import 'package:mangayomi/utils/desktop_window.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class NovelReaderView extends ConsumerStatefulWidget {
  final int chapterId;
  const NovelReaderView({super.key, required this.chapterId});

  @override
  ConsumerState<NovelReaderView> createState() => _NovelReaderViewState();
}

class _NovelReaderViewState extends ConsumerState<NovelReaderView> {
  late final Chapter chapter = chapterRepository.getById(widget.chapterId);

  String? _kept;

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(getHtmlContentProvider(chapter: chapter));
    if (result case AsyncData(:final value)
        when !identical(value.$1, _kept) &&
            (chapter.archivePath ?? '').isEmpty &&
            settingsRepository.current.incognitoMode != true) {
      unawaited(ChapterCache().keepText(chapter, _kept = value.$1));
    }

    return NovelWebView(chapter: chapter, result: result);
  }
}

class NovelWebView extends ConsumerStatefulWidget {
  const NovelWebView({super.key, required this.chapter, required this.result});

  final Chapter chapter;
  final AsyncValue<(String, EpubNovel?)> result;

  @override
  ConsumerState createState() {
    return _NovelWebViewState();
  }
}

class _NovelWebViewState extends ConsumerState<NovelWebView>
    with TickerProviderStateMixin, WidgetsBindingObserver, ReaderAutoScroll {
  @override
  ValueNotifier<bool> get autoScrollEnabled => _autoScroll;
  @override
  ValueNotifier<double> get autoScrollSpeed => _pageOffset;
  @override
  ScrollController get autoScrollController => _place.scrollController;
  @override
  bool get canAutoScroll => _readerMode.isContinuous;

  Chapter get chapter => widget.chapter;

  late final NovelReaderController readerController;
  ProviderSubscription<Object?>? _controllerHold;
  late final NovelStraightOn _straightOn;
  late final NovelPlace _place;
  late final NovelPages _pages;
  late final NovelVoice _voice;
  late PageMode _pageMode = readerController.getPageMode();
  late final _readerModeNotifier = ValueNotifier<ReaderMode>(
    readerController.getReaderMode(),
  );
  ReaderMode get _readerMode => _readerModeNotifier.value;
  set _readerMode(ReaderMode mode) => _readerModeNotifier.value = mode;
  int? _discordReaderSession;

  void _savePlace({bool leaving = false}) {
    if (_place.overtaken) return;
    _pages.settlePlace(_readerMode);
    _place.save(leaving: leaving);
  }

  @override
  void dispose() {
    // On a chapter switch the new reader already owns wakelock and fullscreen
    final switching = ReaderChapterNavigation.consume();
    _controllerHold?.close();
    unawaited(_downloads.cancel());
    WidgetsBinding.instance.removeObserver(this);
    _savePlace(leaving: switching);
    // After the save above, it may mark this chapter read
    if (!switching) unawaited(PendingDownloadDeletions.flush());
    disposeAutoScroll();
    _autoScroll.removeListener(onAutoScrollChanged);
    _autoScroll.value = false;
    _autoScroll.dispose();
    _autoScrollPage.dispose();
    _readerModeNotifier.dispose();
    _keyboardFocusNode.dispose();
    _voice.dispose();
    _pages.dispose();
    _place.dispose();
    if (!switching) DesktopWindow.app.isFullScreen = false;
    final discordReaderSession = _discordReaderSession;
    if (discordReaderSession != null) {
      unawaited(discordRpc?.endReaderSession(discordReaderSession));
    }
    if (!switching) KeepAwake.release(KeepAwake.reading);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final keepOn = ref.read(keepScreenOnReaderStateProvider);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _place.pauseClock();
      if (keepOn) {
        KeepAwake.release(KeepAwake.reading);
      }
      _savePlace();
    } else if (state == AppLifecycleState.resumed) {
      _place.startClock();
      if (keepOn) {
        KeepAwake.hold(KeepAwake.reading);
      }
      _voice.catchUp();
    }
  }

  @override
  void initState() {
    super.initState();
    final controller = novelReaderControllerProvider(chapter: chapter);
    _controllerHold = ref.listenManual(controller, (_, _) {});
    readerController = ref.read(controller.notifier);
    _straightOn = NovelStraightOn(context, chapter, beside: () => _around);
    _place = NovelPlace(
      readerController,
      chapter,
      openAt: _straightOn.openAt,
      onRest: _savePlace,
    );
    _pages = NovelPages(_place);
    _voice = NovelVoice(
      context,
      ref,
      readerController,
      chapter,
      changed: () => setState(() {}),
      follow: (paragraph) {
        _place.scrollToParagraph(
          NovelTtsService.instance.paragraphs,
          paragraph,
        );
        _pages.follow(paragraph);
      },
      openNext: () => _goToChapter(true, confirmGap: false),
    );
    _downloads = downloadRepository.watchDownloadedChanges().listen((_) {
      if (!mounted || !readerController.getManga().goesByDownloads) return;
      setState(() => _around = readerController.readNeighbours());
    });
    WidgetsBinding.instance.addObserver(this);
    _autoScroll.addListener(onAutoScrollChanged);
    if (ref.read(keepScreenOnReaderStateProvider)) {
      KeepAwake.hold(KeepAwake.reading);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) downloadAhead(ref, chapter);
      setState(() {});
      if (_autoScroll.value && _readerMode.isContinuous) {
        startAutoScroll();
      }
    });
    _discordReaderSession = discordRpc?.beginReaderSession();
    discordRpc?.showChapterDetails(ref, chapter);
    _voice.start();
  }

  late final Map<String, String>? imageHeaders =
      readerController.getManga().isLocalArchive != true
      ? ref.read(
          headersProvider(
            source: readerController.getManga().source!,
            lang: readerController.getManga().lang!,
            sourceId: readerController.getManga().sourceId,
          ),
        )
      : null;

  late final StreamSubscription<void> _downloads;
  late var _around = readerController.readNeighbours();

  Widget _endPage() => ChapterTransitionPage(
    currentChapter: chapter,
    nextChapter: _around.next,
    mangaName: readerController.getMangaName(),
    readerMode: _readerMode,
  );

  bool _isView = false;
  final _keyboardFocusNode = FocusNode();

  Color _backgroundColor(BuildContext context) =>
      context.shiori.color.ink1.withValues(alpha: Alphas.chrome);

  void _setFullScreen() => ref
      .read(fullScreenReaderStateProvider.notifier)
      .set(DesktopWindow.app.toggleFullScreen());

  late final _autoScroll = ValueNotifier(
    readerController.autoScrollValues().$1,
  );
  late final _pageOffset = ValueNotifier(
    readerController.autoScrollValues().$2,
  );
  late final _autoScrollPage = ValueNotifier(_autoScroll.value);

  Future<bool> _goToChapter(bool next, {bool confirmGap = true}) async {
    final around = readerController.readNeighbours();
    final chapter = next ? around.next : around.previous;
    if (chapter == null) return false;
    if (next &&
        confirmGap &&
        !await confirmSkippingMissingChapters(
          context,
          readerController,
          chapter,
        )) {
      return false;
    }
    if (!mounted) return false;
    ReaderChapterNavigation.markNavigatingToChapter();
    return pushReplacementMangaReaderView(context: context, chapter: chapter);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(keepScreenOnReaderStateProvider, (_, next) {
      if (next) {
        KeepAwake.hold(KeepAwake.reading);
      } else {
        KeepAwake.release(KeepAwake.reading);
      }
    });
    final fullScreenReader = ref.watch(fullScreenReaderStateProvider);
    final doublePageAuto = ref.watch(novelDoublePageAutoStateProvider);
    final orientation = MediaQuery.orientationOf(context);
    final effectivePageMode = doublePageAuto
        ? (orientation == Orientation.landscape
              ? PageMode.doublePage
              : PageMode.onePage)
        : _pageMode;

    _pages.sync(
      pageMode: effectivePageMode,
      readerMode: _readerMode,
      autoScroll: _autoScroll,
      stopAutoScroll: stopAutoScroll,
      startAutoScroll: startAutoScroll,
    );

    return ReaderKeyboardHandler(
      onEscape: () => Navigator.pop(context),
      onFullScreen: _setFullScreen,
      onNextChapter: () => _goToChapter(true),
      onPreviousChapter: () => _goToChapter(false),
      onNextPage: () => _onBtnTapped(100),
      onPreviousPage: () => _onBtnTapped(-100),
      onToggleUI: _isViewFunction,
      onShowShortcuts: () => showReaderShortcuts(
        context,
        zoom: false,
        bindings: ref.read(keyBindingsStateProvider),
      ),
      bindings: ref.watch(keyBindingsStateProvider),
    ).wrapWithKeyboardListener(
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is ScrollStartNotification) {
            if (notification.dragDetails != null) {
              isUserDragging = true;
            }
          } else if (notification is ScrollEndNotification) {
            isUserDragging = false;
          }
          if (notification is UserScrollNotification) {
            if (notification.direction == ScrollDirection.idle) {
              if (_isView) {
                _isViewFunction();
              }
            }
          }
          _straightOn.pull(notification);
          return true;
        },
        child: stillUnderFingers(
          child: Material(
            child: SafeArea(
              top: !fullScreenReader,
              bottom: false,
              child: widget.result.when(
                data: (data) {
                  final (html, epubBook) = data;
                  _place.html = html;
                  final paged = !_readerMode.isContinuous;
                  return Stack(
                    children: [
                      Column(
                        children: [
                          Flexible(
                            child: Builder(
                              builder: (context) {
                                _place.endPageExtent = _straightOn.atEnd
                                    ? 0
                                    : MediaQuery.sizeOf(context).height * 0.7;
                                return NovelTextArea(
                                  html: html,
                                  epubBook: epubBook,
                                  imageHeaders: imageHeaders,
                                  place: _place,
                                  pages: _pages,
                                  voice: _voice,
                                  paged: paged,
                                  endPage: _straightOn.atEnd
                                      ? null
                                      : _endPage(),
                                  onTap: _isViewFunction,
                                  onRestored: () {
                                    if (_autoScroll.value &&
                                        _readerMode.isContinuous) {
                                      startAutoScroll();
                                    }
                                  },
                                );
                              },
                            ),
                          ),
                          if (ref.watch(novelShowScrollPercentageStateProvider))
                            NovelProgressBanner(
                              place: _place,
                              pages: _pages,
                              paged: paged,
                              isDouble:
                                  effectivePageMode == PageMode.doublePage,
                            ),
                        ],
                      ),
                      ReaderInteractiveHitTestBlocker(
                        child: NovelTapZones(
                          usePageTapZones: ref.watch(
                            novelTapToScrollStateProvider,
                          ),
                          isContinuousMode: _readerMode.isContinuous,
                          onPageStep: _onBtnTapped,
                          onToggleUi: _isViewFunction,
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: ShioriSpace.s48,
                        child: StreamBuilder(
                          stream: _place.rebuild.stream,
                          builder: (context, _) => Center(
                            child: OtherPlaceOffer(
                              mangaId: chapter.mangaId,
                              chapterId: chapter.id,
                              here: _place.offset,
                              offer: (place) => textPlaceOffer(
                                context,
                                place,
                                chapterId: chapter.id,
                                shown: _place.fraction,
                              ),
                            ),
                          ),
                        ),
                      ),
                      _appBar(),
                      _bottomBar(effectivePageMode),
                      ReaderAutoScrollButton(
                        isContinuousMode: _readerMode.isContinuous,
                        isUiVisible: _isView,
                        autoScrollPage: _autoScrollPage,
                        autoScroll: _autoScroll,
                        onToggle: () {
                          _autoScroll.value = !_autoScroll.value;
                        },
                      ),
                      if (readAloudAvailable && _voice.shown)
                        Positioned(
                          bottom: _isView
                              ? novelBottomBarHeightAbove(context)
                              : 0,
                          left: 0,
                          right: 0,
                          child: TtsPlayerBar(
                            htmlContent: html,
                            startParagraph: () => _voice.startParagraph(
                              paged && _pages.pagination != null
                                  ? _pages.blockShown
                                  : _place.paragraphHere,
                            ),
                            onClose: _voice.close,
                          ),
                        ),
                    ],
                  );
                },
                loading: () => _unread(null),
                error: (error, _) => _unread(
                  widget.result.isRefreshing || widget.result.isReloading
                      ? null
                      : error,
                ),
              ),
            ),
          ),
        ),
      ),
      focusNode: _keyboardFocusNode,
    );
  }

  Widget _unread(Object? error) => NovelUnreadPage(
    chapter: widget.chapter,
    error: error,
    onRetry: () {
      if (mounted) {
        ref.invalidate(getHtmlContentProvider(chapter: widget.chapter));
      }
    },
  );

  void _onBtnTapped(double value) {
    final next = value > 0;
    final stepped = _readerMode.isContinuous
        ? _place.step(next)
        : _pages.step(next);
    if (!stepped) _straightOn.open(next);
  }

  Widget _appBar() {
    return ReaderAppBar(
      chapter: chapter,
      mangaName: readerController.getMangaName(),
      chapterTitle: readerController.getChapterTitle(),
      isVisible: _isView,
      isBookmarked: readerController.getChapterBookmarked(),
      backgroundColor: _backgroundColor,
      onBackPressed: () => Navigator.pop(context),
      onBookmarkPressed: () => setState(readerController.toggleBookmark),
      onWebViewPressed: (chapter.manga.value!.isLocalArchive ?? false)
          ? null
          : () => openChapterPage(context, chapter),
    );
  }

  Widget _bottomBar(PageMode effectivePageMode) {
    return NovelBottomBar(
      chapter: chapter,
      readerController: readerController,
      isVisible: _isView,
      backgroundColor: _backgroundColor,
      place: _place,
      pages: _pages,
      readerMode: _readerMode,
      effectivePageMode: effectivePageMode,
      onPrevious: _around.previous != null ? () => _goToChapter(false) : null,
      onNext: _around.next != null ? () => _goToChapter(true) : null,
      showTts: _voice.shown,
      onLayoutModeCycled: (mode, pageMode) {
        setState(() {
          _readerMode = mode;
          _pageMode = pageMode;
        });
      },
      onToggleTts: _voice.toggle,
      onChapters: _showChapters,
      onOpenSettings: () => _openSettings(effectivePageMode),
    );
  }

  Future<void> _showChapters() async {
    await showChapterListPanel(
      context,
      title: context.l10n.chapters,
      chapter: chapter,
    );
    if (mounted) setState(() {});
  }

  Future<void> _openSettings(PageMode pageMode) async {
    final scrolling = _autoScroll.value;
    _autoScroll.value = false;
    var shown = pageMode;
    await showNovelSettings(
      context,
      readerController: readerController,
      readerMode: _readerModeNotifier,
      pageMode: () => shown,
      onReaderModeChanged: (mode) => setState(() => _readerMode = mode),
      onPageModeChanged: (mode) => setState(() => _pageMode = shown = mode),
      autoScroll: _autoScroll,
      autoScrollPage: _autoScrollPage,
      pageOffset: _pageOffset,
    );
    if (scrolling || _autoScroll.value) {
      if (_autoScrollPage.value && _readerMode.isContinuous) {
        _autoScroll.value = true;
      }
    }
  }

  void _isViewFunction() {
    if (mounted) setState(() => _isView = !_isView);
  }
}
