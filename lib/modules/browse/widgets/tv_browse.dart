import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/browse/browse_screen.dart';
import 'package:mangayomi/modules/browse/extension/extension_screen.dart';
import 'package:mangayomi/modules/browse/providers/browse_initial_tab_provider.dart';
import 'package:mangayomi/modules/browse/sources/sources_screen.dart';
import 'package:mangayomi/modules/browse/widgets/tv_browse_tab_strip.dart';
import 'package:mangayomi/modules/widgets/search_in_bar.dart';
import 'package:mangayomi/modules/main_view/providers/tv_mode_provider.dart';
import 'package:mangayomi/modules/widgets/refresh_action.dart';
import 'package:mangayomi/modules/widgets/tv_row_button.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/services/fetch_item_sources.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class TvBrowse extends ConsumerStatefulWidget {
  const TvBrowse({super.key});

  @override
  ConsumerState<TvBrowse> createState() => _TvBrowseState();
}

class _TvBrowseState extends ConsumerState<TvBrowse>
    with TickerProviderStateMixin {
  final _textEditingController = TextEditingController();

  final _activeRow = ValueNotifier<Object?>(null);
  late TabController _tabBarController;
  late List<BrowseTab> _tabList;
  bool _isSearch = false;

  List<BrowseTab> _computeTabList(bool animeOnly, List<String> hideItems) {
    final kinds = [
      if (!animeOnly && !hideItems.contains("/MangaLibrary")) ItemType.manga,
      if (!hideItems.contains("/AnimeLibrary")) ItemType.anime,
      if (!animeOnly && !hideItems.contains("/NovelLibrary")) ItemType.novel,
    ];
    return [
      for (final part in [BrowseTabKind.sources, BrowseTabKind.extensions])
        for (final kind in kinds) BrowseTab(kind, part),
    ];
  }

  @override
  void initState() {
    super.initState();
    _tabList = _computeTabList(
      ref.read(animeOnlyTvModeProvider),
      ref.read(hideItemsStateProvider),
    );
    _tabBarController = TabController(
      length: _tabList.length,
      initialIndex: _takeRequestedTabIndex(),
      vsync: this,
    )..addListener(_onTabChanged);
  }

  int _takeRequestedTabIndex() {
    final requested = ref.read(browseInitialTabProvider);
    if (requested == null) return 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(browseInitialTabProvider.notifier).clear();
    });
    final index = _tabList.indexOf(requested);
    return index < 0 ? 0 : index;
  }

  void _onTabChanged() => setState(() {
    _textEditingController.clear();
    _isSearch = false;
  });

  @override
  void dispose() {
    _activeRow.dispose();
    _tabBarController.dispose();
    _textEditingController.dispose();
    super.dispose();
  }

  void _open(BrowseTab tab) {
    final index = _tabList.indexOf(tab);
    if (index >= 0) _tabBarController.index = index;
  }

  List<Widget> _actions(bool isExtensionTab, ItemType tabType) {
    final muted = context.shiori.color.fgMuted;
    return [
      _isSearch
          ? SearchInBar(
              onChanged: (_) => setState(() {}),
              onBack: () {
                setState(() => _isSearch = false);
                _textEditingController.clear();
              },
              controller: _textEditingController,
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isExtensionTab)
                  RefreshAction(
                    key: ValueKey(tabType),
                    onRefresh: () => ref.refresh(
                      fetchItemSourcesListProvider(
                        id: null,
                        reFresh: true,
                        itemType: tabType,
                      ).future,
                    ),
                  ),
                if (isExtensionTab && ref.watch(developerModeStateProvider))
                  IconButton(
                    tooltip: context.l10n.add,
                    onPressed: () => context.push('/createExtension'),
                    icon: Icon(Symbols.add_rounded, color: muted),
                  ),
                IconButton(
                  tooltip: isExtensionTab
                      ? MaterialLocalizations.of(context).searchFieldLabel
                      : context.l10n.global_search,
                  splashRadius: 20,
                  onPressed: () {
                    if (isExtensionTab) {
                      setState(() => _isSearch = true);
                    } else {
                      context.push('/globalSearch', extra: (null, tabType));
                    }
                  },
                  icon: Icon(
                    fill: 1,
                    isExtensionTab
                        ? Symbols.search_rounded
                        : Symbols.travel_explore_rounded,
                    color: muted,
                  ),
                ),
              ],
            ),
      IconButton(
        tooltip: context.l10n.filter,
        splashRadius: 20,
        onPressed: () => context.push(
          isExtensionTab ? '/ExtensionLang' : '/sourceFilter',
          extra: tabType,
        ),
        icon: Icon(
          fill: 1,
          isExtensionTab
              ? Symbols.translate_rounded
              : Symbols.filter_list_rounded,
          color: muted,
        ),
      ),
      if (!isExtensionTab)
        IconButton(
          tooltip: context.l10n.discover,
          onPressed: () => context.push('/discover'),
          icon: Icon(Symbols.trending_up_rounded, color: muted),
        ),
      if (!isExtensionTab)
        IconButton(
          tooltip: context.l10n.my_lists,
          onPressed: () => context.push('/myLists'),
          icon: Icon(Symbols.list_alt_rounded, color: muted),
        ),
      if (!_isSearch)
        ShioriMenuButton(
          tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
          items: [
            ShioriMenuItem(
              icon: Symbols.health_and_safety_rounded,
              label: context.l10n.source_check_title,
              onSelected: () => context.push('/sourceCheck'),
            ),
          ],
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final newTabs = _computeTabList(
      ref.watch(animeOnlyTvModeProvider),
      ref.watch(hideItemsStateProvider),
    );
    if (!listEquals(newTabs, _tabList)) {
      final selected = _tabList.isEmpty
          ? null
          : _tabList[_tabBarController.index];
      var initialIndex = selected == null ? -1 : newTabs.indexOf(selected);
      if (initialIndex < 0 && selected != null) {
        initialIndex = newTabs.indexWhere((t) => t.kind == selected.kind);
      }
      if (initialIndex < 0) initialIndex = 0;

      _tabList = newTabs;
      _tabBarController.removeListener(_onTabChanged);
      _tabBarController.dispose();
      _tabBarController = TabController(
        length: _tabList.length,
        initialIndex: _tabList.isEmpty ? 0 : initialIndex,
        vsync: this,
      )..addListener(_onTabChanged);
    }
    if (_tabList.isEmpty) return const SizedBox.shrink();
    final currentTab = _tabList[_tabBarController.index];
    final isExtensionTab = currentTab.kind == BrowseTabKind.extensions;

    ref.listen<BrowseTab?>(browseInitialTabProvider, (_, tab) {
      if (tab == null) return;
      _open(tab);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(browseInitialTabProvider.notifier).clear();
      });
      setState(() {});
    });
    final l10n = context.l10n;
    final horizontalInsets = tvOverscanHorizontalInsets(context);
    return DefaultTabController(
      animationDuration: Duration.zero,
      length: _tabList.length,
      child: Scaffold(
        body: SafeArea(
          bottom: !FloatingNavigationScope.enabledOf(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: horizontalInsets.add(
                  const EdgeInsets.only(top: ShioriSpace.s8, bottom: 2),
                ),
                child: Row(
                  children: [
                    Text(
                      l10n.browse,
                      style: context.shiori.text.screenTitle.copyWith(
                        color: context.shiori.color.fg,
                      ),
                    ),
                    const Spacer(),
                    ..._actions(isExtensionTab, currentTab.type),
                  ],
                ),
              ),
              Padding(
                padding: horizontalInsets.add(
                  const EdgeInsets.symmetric(vertical: ShioriSpace.s8),
                ),
                child: TvBrowseTabStrip(
                  labels: [
                    for (final tab in _tabList)
                      tab.kind == BrowseTabKind.extensions
                          ? tab.type.localizedExtensions(l10n)
                          : tab.type.localizedSources(l10n),
                  ],
                  selectedIndex: _tabBarController.index,
                  onSelected: (index) {
                    _tabBarController.animateTo(index);
                    setState(() {});
                  },
                ),
              ),
              Expanded(
                child: TvRowFocusScope(
                  notifier: _activeRow,
                  child: TabBarView(
                    controller: _tabBarController,
                    children: [
                      for (final tab in _tabList)
                        if (tab.kind == BrowseTabKind.sources)
                          SourcesScreen(
                            itemType: tab.type,
                            onShowExtensions: () => _open(
                              BrowseTab(tab.type, BrowseTabKind.extensions),
                            ),
                          )
                        else
                          ExtensionScreen(
                            query: _textEditingController.text,
                            itemType: tab.type,
                          ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
