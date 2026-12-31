import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/browse/extension/extension_screen.dart';
import 'package:mangayomi/modules/browse/providers/browse_initial_tab_provider.dart';
import 'package:mangayomi/modules/browse/sources/sources_screen.dart';
import 'package:mangayomi/modules/browse/widgets/tv_browse.dart';
import 'package:mangayomi/modules/widgets/search_in_bar.dart';
import 'package:mangayomi/modules/main_view/current_kind.dart';
import 'package:mangayomi/modules/main_view/widgets/kind_pager.dart';
import 'package:mangayomi/modules/main_view/widgets/kind_titles.dart';
import 'package:mangayomi/modules/tracker_library/discover_view.dart';
import 'package:mangayomi/modules/tracker_library/my_lists_view.dart';
import 'package:mangayomi/modules/tracker_library/tracker_shelves.dart';
import 'package:mangayomi/modules/widgets/desktop_keys.dart';
import 'package:mangayomi/modules/widgets/refresh_action.dart';
import 'package:mangayomi/providers/installed_sources_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/services/fetch_item_sources.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/platform_utils.dart';

enum BrowseTabKind { sources, extensions, discover, lists }

class BrowseTab {
  final ItemType type;
  final BrowseTabKind kind;

  const BrowseTab(this.type, this.kind);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BrowseTab && type == other.type && kind == other.kind;

  @override
  int get hashCode => Object.hash(type, kind);
}

class BrowseScreen extends StatelessWidget {
  const BrowseScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      isTv ? const TvBrowse() : const _Browse();
}

class _Browse extends ConsumerStatefulWidget {
  const _Browse();

  @override
  ConsumerState<_Browse> createState() => _BrowseState();
}

class _BrowseState extends ConsumerState<_Browse> {
  var _part = BrowseTabKind.sources;

  final _query = TextEditingController();
  bool _searching = false;

  var _asked = '';

  final _shelves = <KindTab, GlobalKey<TrackerShelvesState>>{};

  ItemType? _opening;

  late final KindPagerPosition<ItemType> _position;

  @override
  void initState() {
    super.initState();
    final asked = ref.read(browseInitialTabProvider);
    _part = asked?.kind ?? _part;
    _opening = asked?.type;
    _position = KindPagerPosition((
      kind: _opening ?? ref.read(currentKindProvider),
      tab: _part,
    ));
    if (asked == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _open(asked);
      _done();
    });
  }

  @override
  void dispose() {
    _query.dispose();
    _position.dispose();
    super.dispose();
  }

  void _open(BrowseTab tab) {
    if (ref.read(visibleKindsProvider).contains(tab.type)) {
      ref.read(currentKindProvider.notifier).set(tab.type);
    }
    _part = tab.kind;
  }

  void _done() {
    ref.read(browseInitialTabProvider.notifier).clear();
    setState(() => _opening = null);
  }

  void _turn(ItemType kind, BrowseTabKind part) {
    setState(() {
      _part = part;
      _stopSearching();
    });
    ref.read(currentKindProvider.notifier).set(kind);
  }

  void _stopSearching() {
    _query.clear();
    _asked = '';
    _searching = false;
  }

  bool _closeSearch() {
    if (!_searching) return false;
    setState(_stopSearching);
    return true;
  }

  void _ask(String words) => setState(() => _asked = words.trim());

  String? _searchTracker(ItemType kind) {
    final tracker = shownTracker(ref, kind);
    if (tracker == null) return null;
    final l10n = context.l10n;
    return l10n.search_name(trackerName(l10n, tracker.syncId));
  }

  GlobalKey<TrackerShelvesState> _shelvesOf(KindTab page) =>
      _shelves.putIfAbsent(page, GlobalKey.new);

  void _searchAll(ItemType type) =>
      context.push('/globalSearch', extra: (null, type));

  void _find(ItemType type) {
    if (_part == BrowseTabKind.extensions) {
      setState(() => _searching = true);
    } else {
      _searchAll(type);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<BrowseTab?>(browseInitialTabProvider, (_, tab) {
      if (tab == null) return;
      _open(tab);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _done();
      });
      setState(() {});
    });
    ref.listen(currentKindProvider, (_, _) => setState(_stopSearching));
    final kinds = ref.watch(visibleKindsProvider);
    if (kinds.isEmpty) return const SizedBox.shrink();
    final current = ref.watch(currentKindProvider);
    final opening = _opening;
    final shown = kinds.contains(opening) ? opening! : current;
    final kind = kinds.contains(shown) ? shown : kinds.first;
    return PageKeys(
      find: () => _find(kind),
      close: _closeSearch,
      child: PopScope(
        canPop: !_searching,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _closeSearch();
        },
        child: _page(kind, kinds),
      ),
    );
  }

  Widget _page(ItemType kind, List<ItemType> kinds) {
    final l10n = context.l10n;
    final onLists = _part == BrowseTabKind.lists;
    final words = !_searching
        ? ''
        : onLists
        ? _asked
        : _query.text;
    final bar = AppBar(
      automaticallyImplyLeading: false,
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: Colors.transparent,
      title: _searching
          ? null
          : KindTitles(
              kinds: kinds,
              nameOf: (kind) => kind.localized(l10n),
              selected: kind,
              position: _position,
              onSelected: (kind) => _turn(kind, _part),
              waiting: {
                for (final type in kinds)
                  type: ref.watch(extensionUpdateCountProvider(type)),
              },
            ),
      actions: _searching
          ? [
              SearchInBar(
                alone: true,
                controller: _query,
                onChanged: onLists ? null : (_) => setState(() {}),
                onSubmitted: onLists ? _ask : null,
                onCleared: onLists ? () => _ask('') : null,
                onBack: _closeSearch,
                hint: onLists ? _searchTracker(kind) : l10n.search_extensions,
              ),
            ]
          : _actions(kind, l10n),
    );
    return Scaffold(
      appBar: _searching ? bar : TurnsKinds(position: _position, child: bar),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_searching)
            TurnsKinds(
              position: _position,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  ShioriSpace.s16,
                  ShioriSpace.s4,
                  ShioriSpace.s16,
                  0,
                ),
                child: ShioriSearchField.opens(
                  hint: _part == BrowseTabKind.extensions
                      ? l10n.search_extensions
                      : l10n.creator_search_all,
                  onTap: () => _find(kind),
                ),
              ),
            ),
          Expanded(
            child: KindPager<ItemType>(
              position: _position,
              tabs: {for (final kind in kinds) kind: BrowseTabKind.values},
              shown: (kind: kind, tab: _part),
              tabOf: (_) => _part,
              onTurned: (page) => _turn(page.kind, page.tab as BrowseTabKind),
              words: (kind) => [
                Tab(text: l10n.sources),
                Tab(child: _ExtensionsWord(kind)),
                Tab(text: l10n.discover),
                Tab(text: l10n.my_lists),
              ],
              ahead: (page) => page.tab == BrowseTabKind.sources,
              given: (page) => page.kind == kind ? words : '',
              page: (page) => switch (page.tab as BrowseTabKind) {
                BrowseTabKind.sources => SourcesScreen(
                  itemType: page.kind,
                  onShowExtensions: () =>
                      _turn(page.kind, BrowseTabKind.extensions),
                ),
                BrowseTabKind.extensions => ExtensionScreen(
                  itemType: page.kind,
                  query: page.kind == kind ? words : '',
                ),
                BrowseTabKind.discover => DiscoverView(
                  shelves: _shelvesOf(page),
                  itemType: page.kind,
                ),
                BrowseTabKind.lists => MyListsView(
                  shelves: _shelvesOf(page),
                  itemType: page.kind,
                  query: page.kind == kind ? words : '',
                ),
              },
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _actions(ItemType kind, AppLocalizations l10n) {
    final muted = context.shiori.color.fgMuted;
    return [
      if (_part == BrowseTabKind.sources)
        IconButton(
          tooltip: l10n.filter,
          onPressed: () => context.push('/sourceFilter', extra: kind),
          icon: Icon(Symbols.filter_list_rounded, color: muted),
        ),
      if (_part == BrowseTabKind.extensions) ...[
        RefreshAction(
          key: ValueKey((kind, _part)),
          onRefresh: () => ref.refresh(
            fetchItemSourcesListProvider(
              id: null,
              reFresh: true,
              itemType: kind,
            ).future,
          ),
        ),
      ],
      if (_part == BrowseTabKind.discover ||
          _part == BrowseTabKind.lists && _searchTracker(kind) != null)
        RefreshAction(
          key: ValueKey((kind, _part)),
          onRefresh: () async =>
              _shelvesOf((kind: kind, tab: _part)).currentState?.refresh(),
        ),
      if (_part == BrowseTabKind.lists)
        if (_searchTracker(kind) case final search?)
          IconButton(
            tooltip: search,
            onPressed: () => setState(() => _searching = true),
            icon: Icon(Symbols.manage_search_rounded, color: muted),
          ),
      ShioriMenuButton(
        tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
        items: [
          ShioriMenuItem(
            icon: Symbols.translate_rounded,
            label: l10n.filter_languages,
            onSelected: () => context.push('/ExtensionLang', extra: kind),
          ),
          ShioriMenuItem(
            icon: Symbols.source_rounded,
            label: l10n.manage_repositories,
            onSelected: () => context.push('/SourceRepositories'),
          ),
          ShioriMenuItem(
            icon: Symbols.health_and_safety_rounded,
            label: l10n.source_check_title,
            onSelected: () => context.push('/sourceCheck'),
          ),
          ShioriMenuItem(
            icon: Symbols.extension_off_rounded,
            label: l10n.sourceless_title,
            onSelected: () => context.push('/sourcelessTitles'),
          ),
          if (ref.watch(developerModeStateProvider))
            ShioriMenuItem(
              icon: Symbols.add_rounded,
              label: l10n.create_extension,
              onSelected: () => context.push('/createExtension'),
            ),
        ],
      ),
    ];
  }
}

class _ExtensionsWord extends ConsumerWidget {
  const _ExtensionsWord(this.itemType);

  final ItemType itemType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(extensionUpdateCountProvider(itemType));
    final word = Text(context.l10n.extensions);
    if (count == 0) return word;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        word,
        PositionedDirectional(
          end: -ShioriSpace.s24,
          width: ShioriSpace.s24 - ShioriSpace.s4,
          top: 0,
          bottom: 0,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Text(
                '$count',
                softWrap: false,
                overflow: TextOverflow.visible,
                style: context.shiori.text.meta.copyWith(
                  color: context.shiori.color.fgMuted,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
