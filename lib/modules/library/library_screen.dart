import 'package:mangayomi/modules/library/library_search.dart';
import 'package:mangayomi/modules/widgets/restore_bottom_padding.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/providers/isar_providers.dart';
import 'package:mangayomi/modules/library/providers/library_pages.dart';
import 'package:mangayomi/modules/library/providers/library_state_provider.dart';
import 'package:mangayomi/modules/library/tv_home/tv_anime_home_view.dart';
import 'package:mangayomi/modules/library/utils/last_category.dart';
import 'package:mangayomi/modules/library/widgets/category_sheet.dart';
import 'package:mangayomi/modules/library/widgets/continue_shelf.dart';
import 'package:mangayomi/modules/library/widgets/library_app_bar.dart';
import 'package:mangayomi/modules/library/widgets/library_body.dart';
import 'package:mangayomi/modules/library/widgets/library_selection.dart';
import 'package:mangayomi/modules/main_view/current_kind.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:mangayomi/modules/main_view/providers/tv_mode_provider.dart';
import 'package:mangayomi/modules/main_view/widgets/kind_pager.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';
import 'package:mangayomi/modules/browse/sourceless/missing_sources.dart';
import 'package:mangayomi/modules/widgets/bottom_select_bar.dart';
import 'package:mangayomi/modules/widgets/clear_of_cutout.dart';
import 'package:mangayomi/modules/widgets/desktop_keys.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/providers/category_providers.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/category_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class LibraryScreen extends ConsumerStatefulWidget {
  final ItemType itemType;
  final LibrarySearch? search;

  final bool pushed;

  const LibraryScreen({
    required this.itemType,
    required this.search,
    this.pushed = false,
    super.key,
  });

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  late ItemType _kind = widget.itemType;

  late final Map<ItemType, Object> _tabs;
  late final KindPagerPosition<ItemType> _position;

  bool _others = false;
  Timer? _othersSoon;

  bool _searchOpen = false;
  bool _ignoreFilters = false;
  final _query = TextEditingController();
  Timer? _searchDebounce;

  /// onHide is the last reliable call before the OS may kill the app
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    if (widget.search != null) _openSearch(widget.search!);
    final settings = settingsRepository.currentOrNull;
    _tabs = {
      for (final kind in ItemType.values) kind: lastLibraryTab(settings, kind),
    };
    _position = KindPagerPosition((kind: _kind, tab: _tabs[_kind]!));
    _lifecycleListener = AppLifecycleListener(onHide: _saveTabs);
    ref.listenManual(routerCurrentLocationStateProvider, (previous, next) {
      if (NavGroup.of(previous) == NavGroup.library &&
          NavGroup.of(next) != NavGroup.library &&
          ref.read(mangasListStateProvider).isNotEmpty) {
        clearLibrarySelection(ref);
      }
    });
  }

  void _openSearch(LibrarySearch search) {
    _searchOpen = true;
    _ignoreFilters = search.ignoreFilters;
    _query.text = search.query;
  }

  @override
  void didUpdateWidget(LibraryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.itemType != oldWidget.itemType) _kind = widget.itemType;
    final search = widget.search;
    if (search != null && !identical(search, oldWidget.search)) {
      _openSearch(search);
    }
  }

  /// Not on every tab change, writing a setting rebuilds the library
  void _saveTabs() {
    final settings = settingsRepository.currentOrNull;
    if (settings == null) return;
    final changed = [
      for (final kind in ItemType.values)
        if (lastLibraryTab(settings, kind) != _tabs[kind]) kind,
    ];
    if (changed.isEmpty) return;
    settingsRepository.update((s) {
      for (final kind in changed) {
        setLastLibraryTab(s, kind, _tabs[kind]!);
      }
    });
  }

  @override
  void dispose() {
    _saveTabs();
    _lifecycleListener.dispose();
    _othersSoon?.cancel();
    _searchDebounce?.cancel();
    _query.dispose();
    _position.dispose();
    super.dispose();
  }

  void _turn(KindTab page) {
    final tabs = ref.read(libraryTabsProvider(page.kind));
    setState(() {
      _kind = page.kind;
      if (tabs.length > 1 && tabs.contains(page.tab)) {
        _tabs[page.kind] = page.tab;
      }
    });
    if (page.kind == widget.itemType || widget.pushed) return;
    context.go(libraryRouteFor(page.kind));
  }

  bool _closeSearch() {
    if (!_searchOpen) return false;
    if (widget.pushed) {
      context.pop();
      return true;
    }
    _query.clear();
    setState(() => _searchOpen = false);
    return true;
  }

  bool _closeSelectionOrSearch() {
    if (!ref.read(isLongPressedStateProvider)) return _closeSearch();
    clearLibrarySelection(ref);
    return true;
  }

  void _onQuery() {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final error = ref.watch(
      getSettingsStreamProvider.select(
        (s) => s.hasError ? s.error.toString() : null,
      ),
    );
    if (error != null) {
      return ErrorState(
        detail: error,
        onRetry: () => ref.invalidate(getSettingsStreamProvider),
      );
    }
    if (isTv &&
        !widget.pushed &&
        _kind == ItemType.anime &&
        ref.watch(tvHomeStyleProvider)) {
      return const TvAnimeHomeView();
    }
    final selecting = ref.watch(isLongPressedStateProvider);
    return PageKeys(
      find: () => setState(() => _searchOpen = true),
      close: _closeSelectionOrSearch,
      child: PopScope(
        canPop: !selecting && (!_searchOpen || widget.pushed),
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _closeSelectionOrSearch();
        },
        child: _page(context, selecting: selecting),
      ),
    );
  }

  Widget _page(BuildContext context, {required bool selecting}) {
    final visible = ref.watch(visibleKindsProvider);
    final kinds = isTv
        ? [_kind]
        : [...visible, if (!visible.contains(_kind)) _kind];
    final query = _searchOpen ? _query.text : '';
    final searching = query.isNotEmpty;
    final tabs = {
      for (final kind in kinds)
        kind: searching
            ? const [LibraryTab.search]
            : kind == _kind || _others
            ? ref.watch(libraryTabsProvider(kind))
            : const [LibraryTab.all],
    };
    Object tabOf(ItemType kind) =>
        tabs[kind]!.contains(_tabs[kind]) ? _tabs[kind]! : tabs[kind]!.first;
    LibraryPage pageOf(KindTab page) =>
        (kind: page.kind, tab: page.tab, query: '', ignoreFilters: false);
    LibraryPage searchOf(ItemType kind) => (
      kind: kind,
      tab: LibraryTab.search,
      query: query,
      ignoreFilters: _ignoreFilters,
    );
    final shown = (kind: _kind, tab: tabOf(_kind));
    if (!_others && !isTv) _readOthersSoon(pageOf(shown));
    final marked = searching && selecting
        ? ref.watch(mangasListStateProvider).firstOrNull
        : null;
    final selected = marked == null
        ? _kind
        : mangaRepository.findById(marked)?.itemType ?? _kind;

    final navBarInset = selecting ? 0.0 : MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      extendBody: selecting && FloatingNavigationScope.enabledOf(context),
      appBar: LibraryAppBar(
        page: searching ? searchOf(selected) : pageOf(shown),
        kinds: kinds,
        position: _position,
        onKind: (kind) => _turn((kind: kind, tab: tabOf(kind))),
        searchOpen: _searchOpen,
        query: _query,
        onSearchOpened: () => setState(() => _searchOpen = true),
        onSearchClosed: _closeSearch,
        onQuery: _onQuery,
      ),
      body: RestoreBottomPadding(
        bottom: navBarInset,
        child: ClearOfCutout(
          child: KindPager<ItemType>(
            position: _position,
            tabs: tabs,
            shown: shown,
            tabOf: tabOf,
            onTurned: _turn,
            turning: searching
                ? KindTurning.off
                : selecting
                ? KindTurning.withinKind
                : KindTurning.round,
            words: (kind) => _words(kind, tabs[kind]!),
            above: isTv
                ? null
                : (kind) => _searchOpen
                      ? const SizedBox.shrink()
                      : OffWhileSelecting(
                          selecting: selecting,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const MissingSourcesLine(),
                              ContinueShelf(itemType: kind),
                            ],
                          ),
                        ),
            after: (kind) => IconButton(
              tooltip: context.l10n.add_category,
              onPressed: () => addCategory(context, kind),
              icon: const Icon(Symbols.add_rounded),
            ),
            given: (page) => (
              pageOf(page),
              _searchOpen,
              searching ? (query, _ignoreFilters, selected) : null,
            ),
            page: (page) => page.tab == LibraryTab.search
                ? LibrarySearchResults(
                    pages: [
                      searchOf(page.kind),
                      for (final kind in kinds)
                        if (kind != page.kind) searchOf(kind),
                    ],
                    selecting: selected,
                    onIgnoreFilters: (value) =>
                        setState(() => _ignoreFilters = value),
                  )
                : LibraryBody(page: pageOf(page), searchOpen: _searchOpen),
            ahead: isTv ? null : (page) => page.tab != LibraryTab.search,
            // A page of covers takes about 20 MB
            keep: isTv ? 1 : 6,
          ),
        ),
      ),
      bottomNavigationBar: LibrarySelectBar(itemType: selected),
    );
  }

  void _readOthersSoon(LibraryPage shown) {
    if (_othersSoon != null ||
        !ref.watch(libraryPageProvider(shown)).hasValue) {
      return;
    }
    _othersSoon = Timer(ShioriMotion.enter, () {
      setState(() => _others = true);
    });
  }

  List<Widget>? _words(ItemType kind, List<Object> tabs) {
    if (tabs.first != LibraryTab.all) return null;
    final categories = {
      for (final category
          in ref.watch(getMangaCategorieStreamProvider(itemType: kind)).value ??
              const <Category>[])
        category.id: category,
    };
    final tabbed = ref.watch(
      librarySwitchStateProvider(
        itemType: kind,
        which: LibrarySwitch.categoryTabs,
      ),
    );
    if (categories.isEmpty || !tabbed) return null;
    final counted = ref.watch(
      librarySwitchStateProvider(
        itemType: kind,
        which: LibrarySwitch.numbersOfItems,
      ),
    );
    return [
      for (final tab in tabs)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: () => _held(kind, tab, categories[tab]),
          onSecondaryTap: () => _held(kind, tab, categories[tab]),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Tab(text: tabName(context.l10n, tab, categories[tab])),
              if (counted) CategoryBadge(kind: kind, tab: tab),
            ],
          ),
        ),
    ];
  }

  void _held(ItemType kind, Object tab, Category? category) =>
      showCategorySheet(
        context,
        itemType: kind,
        title: tabName(context.l10n, tab, category),
        category: category,
        onHide: () => _hide(category!),
      );

  void _hide(Category category) {
    final kind = category.forItemType;
    final tabs = ref.read(libraryTabsProvider(kind));
    final at = tabs.indexOf(category.id!);
    final open = _tabs[kind] == category.id;
    if (open && tabs.length > 1) {
      setState(
        () => _tabs[kind] = tabs[at == tabs.length - 1 ? at - 1 : at + 1],
      );
    }
    unawaited(categoryRepository.setHidden(category, true));
    botToast(
      context.l10n.category_hidden(category.name!),
      tone: ShioriToastTone.success,
      actions: [
        ShioriToastAction(context.l10n.undo, () {
          unawaited(categoryRepository.setHidden(category, false));
          if (open && mounted) setState(() => _tabs[kind] = category.id!);
        }),
      ],
    );
  }
}
