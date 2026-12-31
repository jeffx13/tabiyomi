import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/activity/activity_part.dart';
import 'package:mangayomi/modules/history/history_tab.dart';
import 'package:mangayomi/modules/activity/activity_chips.dart';
import 'package:mangayomi/modules/activity/activity_selection.dart';
import 'package:mangayomi/modules/widgets/search_in_bar.dart';
import 'package:mangayomi/modules/main_view/current_kind.dart';
import 'package:mangayomi/modules/main_view/nav_destinations.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:mangayomi/modules/main_view/widgets/kind_pager.dart';
import 'package:mangayomi/modules/main_view/widgets/kind_titles.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';
import 'package:mangayomi/modules/upcoming/upcoming_tab.dart';
import 'package:mangayomi/modules/updates/providers/new_updates_provider.dart';
import 'package:mangayomi/modules/updates/providers/updates_last_seen_provider.dart';
import 'package:mangayomi/modules/updates/updates_tab.dart';
import 'package:mangayomi/modules/widgets/bottom_select_bar.dart';
import 'package:mangayomi/modules/widgets/desktop_keys.dart';
import 'package:mangayomi/modules/widgets/restore_bottom_padding.dart';
import 'package:mangayomi/modules/widgets/selection_app_bar.dart';
import 'package:mangayomi/modules/widgets/tv_pill.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/update_errors_provider.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class ActivityScreen extends ConsumerStatefulWidget {
  const ActivityScreen({required this.part, this.pushed = false, super.key});

  final ActivityPart part;

  final bool pushed;

  @override
  ConsumerState<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends ConsumerState<ActivityScreen> {
  late ActivityPart _part = widget.part;
  late final _position = KindPagerPosition<ActivityPart>((
    kind: _part,
    tab: _part,
  ));

  final _searches = <ActivityPart, TextEditingController>{};

  final _history = GlobalKey<HistoryTabState>();
  final _updates = GlobalKey<UpdateTabState>();

  var _selected = 0;

  var _actions = const <ShioriBarAction>[];

  var _looking = false;

  late final ProviderContainer _container;

  late final AppLifecycleListener _leaving;

  bool get _updatesShown =>
      _part == ActivityPart.updates &&
      (widget.pushed ||
          isUpdatesLocation(ref.read(routerCurrentLocationStateProvider)));

  @override
  void initState() {
    super.initState();
    _position.addListener(_onTurned);
    _leaving = AppLifecycleListener(
      onHide: () {
        if (!_looking) return;
        ref.read(updatesLastSeenStateProvider.notifier).markSeen();
        _updates.currentState?.catchUp();
      },
    );
    _container = ProviderScope.containerOf(context, listen: false);
    ref.listenManual<String?>(routerCurrentLocationStateProvider, (
      previous,
      next,
    ) {
      final there = isUpdatesLocation(next);
      if (NavGroup.of(previous) == NavGroup.activity &&
          NavGroup.of(next) != NavGroup.activity) {
        _clearSelection();
      }
      if (there && !_looking) {
        _arrive();
      } else if (!there && next != null && NavDestination.isTab(next)) {
        _leave();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _updatesShown) _arrive();
    });
  }

  @override
  void didUpdateWidget(ActivityScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.part != oldWidget.part) _show(widget.part);
  }

  @override
  void dispose() {
    _leaving.dispose();
    _position.dispose();
    for (final search in _searches.values) {
      search.dispose();
    }
    final selecting = _selected > 0, looking = _looking;
    if (selecting || looking) {
      final container = _container;
      Future(() {
        try {
          if (selecting) {
            container.read(isLongPressedStateProvider.notifier).update(false);
          }
          if (looking) {
            container.read(updatesLastSeenStateProvider.notifier).markSeen();
          }
        } on StateError {
          // The whole app may be gone by now
        }
      });
    }
    super.dispose();
  }

  void _arrive() {
    _looking = true;
    if (ref.read(newUpdatesProvider).isNotEmpty) {
      ref.read(activityKindProvider.notifier).show(null);
    }
    ref.read(updateErrorsProvider.notifier).prune();
  }

  void _onTurned() {
    if (!_looking && _position.shareOf(ActivityPart.updates) == 0) {
      _updates.currentState?.catchUp();
    }
  }

  void _leave() {
    if (!_looking) return;
    _looking = false;
    ref.read(updatesLastSeenStateProvider.notifier).markSeen();
  }

  void _show(ActivityPart part) {
    if (part == _part) return;
    _part = part;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _clearSelection();
      if (!widget.pushed) return;
      part == ActivityPart.updates ? _arrive() : _leave();
    });
  }

  void _turn(ActivityPart part) {
    if (part == _part) return;
    setState(() => _show(part));
    if (!widget.pushed) context.go(part.route);
  }

  ActivitySelection? get _picking => switch (_part) {
    ActivityPart.updates => _updates.currentState,
    ActivityPart.history => _history.currentState,
    ActivityPart.upcoming => null,
  };

  void _clearSelection() {
    _updates.currentState?.clearSelection();
    _history.currentState?.clearSelection();
  }

  void _onSelection(int count) {
    setState(() => _selected = count);
    ref.read(isLongPressedStateProvider.notifier).update(count > 0);
  }

  void _openSearch() {
    setState(() => _searches[_part] ??= TextEditingController());
  }

  bool _closeSearch() {
    final search = _searches[_part];
    if (search == null) return false;
    setState(() => _searches.remove(_part));
    // The field still uses it until the next frame
    WidgetsBinding.instance.addPostFrameCallback((_) => search.dispose());
    return true;
  }

  List<ActivityPart> _parts(List<String> destinations) {
    if (isTv) return [_part];
    final listed = [
      for (final route in destinations)
        for (final part in const [ActivityPart.updates, ActivityPart.history])
          if (part.route == route) part,
    ];
    if (_part != ActivityPart.upcoming && !listed.contains(_part)) {
      listed.add(_part);
    }
    return [...listed, ActivityPart.upcoming];
  }

  String _label(ActivityPart part) => switch (part) {
    ActivityPart.updates => context.l10n.updates,
    ActivityPart.history => context.l10n.history,
    ActivityPart.upcoming => context.l10n.upcoming,
  };

  @override
  Widget build(BuildContext context) {
    if (ref.watch(visibleKindsProvider).isEmpty) return const SizedBox.shrink();
    final kinds = ref.watch(activityKindsProvider);
    final parts = _parts(ref.watch(visibleNavDestinationsProvider));
    ref.listen(activityKindsProvider, (_, _) => _clearSelection());
    final selecting = _selected > 0;

    if (selecting) {
      _actions = _picking?.selectionActions(context) ?? const [];
    }

    final page = Scaffold(
      extendBody: selecting && FloatingNavigationScope.enabledOf(context),
      appBar: selecting
          ? SelectionAppBar(
              count: _selected,
              onClose: _clearSelection,
              onAll: () => _picking?.selectAll(),
            )
          : isTv || _searches.containsKey(_part)
          ? _head(kinds, parts)
          : TurnsKinds(position: _position, child: _head(kinds, parts)),
      bottomNavigationBar: BottomSelectBar(
        isVisible: selecting,
        actions: _actions,
      ),
      body: RestoreBottomPadding(
        bottom: selecting ? 0 : MediaQuery.paddingOf(context).bottom,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!isTv)
              OffWhileSelecting(
                selecting: selecting,
                child: ActivityChips(part: _part),
              ),
            Expanded(
              child: KindPager<ActivityPart>(
                position: _position,
                tabs: {
                  for (final part in parts) part: [part],
                },
                shown: (kind: _part, tab: _part),
                tabOf: (part) => part,
                onTurned: (page) => _turn(page.kind),
                turning: selecting ? KindTurning.off : KindTurning.round,
                words: (_) => null,
                ahead: isTv ? null : (_) => true,
                given: (page) => (kinds, _queryOf(page.kind)),
                page: (page) => _list(page.kind, kinds, _queryOf(page.kind)),
              ),
            ),
          ],
        ),
      ),
    );
    return PageKeys(
      find: _openSearch,
      close: () {
        if (_selected > 0) {
          _clearSelection();
          return true;
        }
        return _closeSearch();
      },
      child: PopScope(
        canPop: !selecting && !_searches.containsKey(_part),
        onPopInvokedWithResult: (popped, _) {
          if (popped) return;
          selecting ? _clearSelection() : _closeSearch();
        },
        child: page,
      ),
    );
  }

  String _queryOf(ActivityPart part) => _searches[part]?.text ?? '';

  Widget _list(ActivityPart part, List<ItemType> kinds, String query) =>
      switch (part) {
        ActivityPart.updates => UpdateTab(
          key: _updates,
          kinds: kinds,
          query: query,
          onRefresh: _check,
          onSelectionChanged: _onSelection,
        ),
        ActivityPart.history => HistoryTab(
          key: _history,
          kinds: kinds,
          query: query,
          offersUnfinished: ActivityChips.shownIn(ref),
          onSelectionChanged: _onSelection,
        ),
        ActivityPart.upcoming => UpcomingTab(kinds: kinds, query: query),
      };

  void _check() => updateKinds(context, ref.read(activityKindsProvider));

  PreferredSizeWidget _head(List<ItemType> kinds, List<ActivityPart> parts) {
    final search = _searches[_part];
    final visible = ref.watch(visibleKindsProvider);
    return AppBar(
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: Colors.transparent,
      centerTitle: false,
      automaticallyImplyLeading: search == null,
      titleSpacing: widget.pushed ? 0 : null,
      leadingWidth: widget.pushed ? kMinInteractiveDimension : null,
      title: search != null
          ? null
          : isTv
          ? Text(
              _label(_part),
              style: context.shiori.text.screenTitle.copyWith(
                color: context.shiori.color.fg,
              ),
            )
          : KindTitles(
              kinds: parts,
              nameOf: _label,
              selected: _part,
              position: _position,
              onSelected: _turn,
              news: {ActivityPart.updates: ref.watch(updatesBadgeProvider)},
              buttons: isDesktop ? 3 : 2,
            ),
      actions: [
        if (search != null)
          SearchInBar(
            controller: search,
            autofocus: search.text.isEmpty,
            onChanged: (_) => setState(() {}),
            onBack: () => _closeSearch(),
          )
        else
          IconButton(
            tooltip: MaterialLocalizations.of(context).searchFieldLabel,
            focusColor: tvIconFocusColor(context),
            onPressed: _openSearch,
            icon: const Icon(Symbols.search_rounded),
          ),
        ...switch (_part) {
          ActivityPart.updates => [
            if (isTv) const ActivityFilterButton(updates: true),
            if (_checkHasButton) _checkButton(),
            ..._more([
              if (!_checkHasButton) _checkItem(),
              _filterItem(updates: true),
            ], () => confirmClearUpdates(context, kinds, kind: _onlyKind)),
          ],
          ActivityPart.history => [
            if (isTv) const ActivityFilterButton(updates: false),
            ..._more([
              _filterItem(updates: false),
            ], () => confirmClearHistory(context, kinds, kind: _onlyKind)),
          ],
          ActivityPart.upcoming => [
            if (_checkHasButton) _checkButton() else ..._more([_checkItem()]),
          ],
        },
      ],
      bottom: isTv && visible.length > 1
          ? PreferredSize(
              preferredSize: const Size.fromHeight(48),
              child: Padding(
                padding: const EdgeInsets.only(bottom: ShioriSpace.s8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: ShioriSpace.s8,
                  children: [
                    for (final kind in [null, ...visible])
                      TvPill(
                        label:
                            kind?.localized(context.l10n) ?? context.l10n.all,
                        selected: kind == ref.watch(activityKindProvider),
                        onTap: () =>
                            ref.read(activityKindProvider.notifier).show(kind),
                      ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  ItemType? get _onlyKind => ActivityChips.shownIn(ref)
      ? ref.read(activityKindsProvider).singleOrNull
      : null;

  bool get _checkHasButton => isDesktop || isTv;

  Widget _checkButton() => IconButton(
    tooltip: context.l10n.refresh,
    focusColor: tvIconFocusColor(context),
    icon: const Icon(Symbols.refresh_rounded),
    onPressed: _check,
  );

  ShioriMenuItem _checkItem() => ShioriMenuItem(
    label: context.l10n.update_library,
    icon: Symbols.refresh_rounded,
    onSelected: _check,
  );

  ShioriMenuItem _filterItem({required bool updates}) => ShioriMenuItem(
    label: context.l10n.filter,
    icon: Symbols.filter_list_rounded,
    onSelected: () => filterActivity(context, ref, updates: updates),
  );

  List<Widget> _more(List<ShioriMenuItem> items, [VoidCallback? empty]) {
    final label = context.l10n.remove_everything;
    return [
      if (isTv)
        IconButton(
          tooltip: label,
          focusColor: tvIconFocusColor(context),
          onPressed: empty,
          icon: const Icon(Symbols.delete_sweep_rounded),
        )
      else
        ShioriMenuButton(
          tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
          items: [
            ...items,
            if (empty != null)
              ShioriMenuItem(
                label: label,
                icon: Symbols.delete_sweep_rounded,
                destructive: true,
                onSelected: empty,
              ),
          ],
        ),
    ];
  }
}
