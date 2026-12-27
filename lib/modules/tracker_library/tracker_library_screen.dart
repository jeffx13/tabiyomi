import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/modules/main_view/current_kind.dart';
import 'package:mangayomi/modules/main_view/widgets/kind_pager.dart';
import 'package:mangayomi/modules/main_view/widgets/kind_titles.dart';
import 'package:mangayomi/modules/tracker_library/account_shelves.dart';
import 'package:mangayomi/modules/tracker_library/tracker_shelves.dart';
import 'package:mangayomi/modules/widgets/desktop_keys.dart';
import 'package:mangayomi/modules/widgets/refresh_action.dart';
import 'package:mangayomi/modules/widgets/search_in_bar.dart';
import 'package:mangayomi/modules/widgets/tv_pill.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/track_state_providers.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

const _trackers = [
  TrackerProviders.anilist,
  TrackerProviders.myAnimeList,
  TrackerProviders.bangumi,
  TrackerProviders.kitsu,
  TrackerProviders.simkl,
  TrackerProviders.trakt,
  TrackerProviders.local,
];

class TrackerLibraryScreen extends ConsumerStatefulWidget {
  const TrackerLibraryScreen({super.key, this.pushed = false});

  final bool pushed;

  @override
  ConsumerState<TrackerLibraryScreen> createState() =>
      _TrackerLibraryScreenState();
}

class _TrackerLibraryScreenState extends ConsumerState<TrackerLibraryScreen> {
  final _accounts = trackRepository.watchAllWithSyncId();
  final _shelves = <KindTab, GlobalKey<TrackerShelvesState>>{};
  late final KindPagerPosition _position;

  final _words = TextEditingController();
  bool _searching = false;

  var _query = '';

  @override
  void initState() {
    super.initState();
    _position = KindPagerPosition((
      kind: ref.read(currentKindProvider),
      tab: TrackerProviders.of(ref.read(lastTrackerProvider)) ?? '',
    ));
  }

  @override
  void dispose() {
    _words.dispose();
    _position.dispose();
    super.dispose();
  }

  bool _closeSearch() {
    if (!_searching) return false;
    setState(() {
      _searching = false;
      _query = '';
      _words.clear();
    });
    return true;
  }

  void _turn(KindTab page) {
    ref
        .read(lastTrackerProvider.notifier)
        .set((page.tab as TrackerProviders).syncId);
    if (page.kind != ref.read(currentKindProvider)) {
      ref.read(currentKindProvider.notifier).set(page.kind);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(currentKindProvider, (_, _) => _closeSearch());
    return StreamBuilder(
      stream: _accounts,
      initialData: trackRepository.getAllPreferences(),
      builder: (_, snapshot) {
        final signedIn = {for (final account in snapshot.data!) account.syncId};
        final trackers = [
          for (final tracker in _trackers)
            if (signedIn.contains(tracker.syncId)) tracker,
        ];
        return trackers.isEmpty ? _signedOut() : _lists(trackers);
      },
    );
  }

  Widget _signedOut() {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.tracking)),
      body: ShioriEmptyState(
        mood: ShioriMood.asleep,
        title: l10n.no_tracker_connected,
        message: l10n.no_tracker_connected_message,
        actionLabel: l10n.login,
        onAction: () => context.push('/track'),
      ),
    );
  }

  Widget _lists(List<TrackerProviders> trackers) {
    final tabs = {
      for (final kind in ref.watch(visibleKindsProvider))
        if (trackers.where((tracker) => tracker.knows(kind)).toList()
            case final known when known.isNotEmpty)
          kind: known,
    };
    if (tabs.isEmpty) tabs[ItemType.anime] = trackers;
    final kinds = [...tabs.keys];
    final current = ref.watch(currentKindProvider);
    final kind = tabs.containsKey(current) ? current : kinds.first;
    final last = TrackerProviders.of(ref.watch(lastTrackerProvider));
    TrackerProviders trackerOf(ItemType kind) =>
        tabs[kind]!.contains(last) ? last! : tabs[kind]!.first;
    final shown = (kind: kind, tab: trackerOf(kind));

    return PageKeys(
      find: () => setState(() => _searching = true),
      close: _closeSearch,
      child: PopScope(
        canPop: !_searching,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _closeSearch();
        },
        child: Scaffold(
          appBar: _head(kinds, shown),
          body: KindPager(
            position: _position,
            tabs: tabs,
            shown: shown,
            tabOf: trackerOf,
            onTurned: _turn,
            words: (kind) => [
              for (final tracker in tabs[kind]!)
                Tab(text: trackerName(context.l10n, tracker.syncId)),
            ],
            given: (page) => page.kind == kind ? _query : '',
            page: (page) => _AccountShelves(
              shelves: _shelves.putIfAbsent(page, GlobalKey.new),
              tracker: page.tab as TrackerProviders,
              itemType: page.kind,
              query: page.kind == kind ? _query : '',
            ),
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _head(List<ItemType> kinds, KindTab shown) {
    final l10n = context.l10n;
    final color = context.shiori.color;
    return AppBar(
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: Colors.transparent,
      centerTitle: false,
      automaticallyImplyLeading: !_searching,
      titleSpacing: widget.pushed ? 0 : null,
      leadingWidth: widget.pushed ? kMinInteractiveDimension : null,
      title: _searching
          ? null
          : isTv
          ? Text(
              l10n.tracking,
              style: context.shiori.text.screenTitle.copyWith(color: color.fg),
            )
          : KindTitles(
              kinds: kinds,
              selected: shown.kind,
              position: _position,
              onSelected: ref.read(currentKindProvider.notifier).set,
            ),
      actions: _searching
          ? [
              SearchInBar(
                alone: true,
                controller: _words,
                onSubmitted: (words) => setState(() => _query = words.trim()),
                onCleared: () => setState(() => _query = ''),
                onBack: _closeSearch,
              ),
            ]
          : [
              RefreshAction(
                key: ValueKey(shown),
                onRefresh: () async => _shelves[shown]?.currentState?.refresh(),
              ),
              IconButton(
                tooltip: MaterialLocalizations.of(context).searchFieldLabel,
                onPressed: () => setState(() => _searching = true),
                icon: Icon(Symbols.search_rounded, color: color.fgMuted),
              ),
            ],
      bottom: isTv && kinds.length > 1
          ? PreferredSize(
              preferredSize: const Size.fromHeight(48),
              child: Padding(
                padding: const EdgeInsets.only(bottom: ShioriSpace.s8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: ShioriSpace.s8,
                  children: [
                    for (final kind in kinds)
                      TvPill(
                        label: kind.localized(l10n),
                        selected: kind == shown.kind,
                        onTap: () =>
                            ref.read(currentKindProvider.notifier).set(kind),
                      ),
                  ],
                ),
              ),
            )
          : null,
    );
  }
}

class _AccountShelves extends StatelessWidget {
  const _AccountShelves({
    required this.shelves,
    required this.tracker,
    required this.itemType,
    required this.query,
  });

  final GlobalKey<TrackerShelvesState> shelves;
  final TrackerProviders tracker;
  final ItemType itemType;
  final String query;

  @override
  Widget build(BuildContext context) => TrackerShelves(
    key: shelves,
    shelves: accountShelves(
      context,
      tracker: tracker,
      itemType: itemType,
      query: query,
    ),
    renew: () => renewAccount(
      ProviderScope.containerOf(context, listen: false),
      tracker.syncId,
    ),
  );
}
