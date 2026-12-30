import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/modules/tracker_library/account_shelves.dart';
import 'package:mangayomi/modules/tracker_library/kind_page.dart';
import 'package:mangayomi/modules/tracker_library/tracker_shelves.dart';
import 'package:mangayomi/modules/widgets/refresh_action.dart';
import 'package:mangayomi/modules/widgets/search_in_bar.dart';
import 'package:mangayomi/modules/widgets/tracker_logo.dart';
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

final _accountsProvider = StreamProvider.autoDispose(
  (ref) => trackRepository.watchAllWithSyncId(),
);

Set<int?> _signedIn(WidgetRef ref) => {
  for (final account
      in ref.watch(_accountsProvider).value ??
          trackRepository.getAllPreferences())
    account.syncId,
};

List<TrackerProviders> _trackersOf(WidgetRef ref, ItemType kind) {
  final signedIn = _signedIn(ref);
  return [
    for (final tracker in _trackers)
      if (signedIn.contains(tracker.syncId) && tracker.knows(kind)) tracker,
  ];
}

TrackerProviders? shownTracker(WidgetRef ref, ItemType kind) {
  final trackers = _trackersOf(ref, kind);
  final last = TrackerProviders.of(ref.watch(lastTrackerProvider));
  return trackers.contains(last) ? last : trackers.firstOrNull;
}

class MyListsView extends ConsumerWidget {
  const MyListsView({
    super.key,
    required this.itemType,
    this.shelves,
    this.query = '',
  });

  final ItemType itemType;

  final GlobalKey<TrackerShelvesState>? shelves;

  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracker = shownTracker(ref, itemType);
    if (tracker == null) {
      final l10n = context.l10n;
      return ShioriEmptyState(
        mood: ShioriMood.asleep,
        title: _signedIn(ref).isEmpty
            ? l10n.no_tracker_connected
            : l10n.no_tracker_for_kind(itemType.localized(l10n)),
        message: l10n.no_tracker_connected_message,
        actionLabel: l10n.login,
        onAction: () => context.push('/track'),
      );
    }
    return TrackerShelves(
      key: shelves,
      head: _TrackerPills(
        trackers: _trackersOf(ref, itemType),
        shown: tracker,
        onSelected: (tracker) =>
            ref.read(lastTrackerProvider.notifier).set(tracker.syncId),
      ),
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
}

class _TrackerPills extends StatelessWidget {
  const _TrackerPills({
    required this.trackers,
    required this.shown,
    required this.onSelected,
  });

  final List<TrackerProviders> trackers;
  final TrackerProviders shown;
  final ValueChanged<TrackerProviders> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SingleChildScrollView(
      key: const PageStorageKey('trackers'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(
        ShioriSpace.s16,
        ShioriSpace.s8,
        ShioriSpace.s16,
        0,
      ),
      child: Row(
        spacing: ShioriSpace.s8,
        children: [
          for (final tracker in trackers)
            if (isTv)
              TvPill(
                label: trackerName(l10n, tracker.syncId),
                selected: tracker == shown,
                onTap: () => onSelected(tracker),
              )
            else
              ChoiceChip(
                avatar: TrackerLogo.round(syncId: tracker.syncId, size: 24),
                label: Text(trackerName(l10n, tracker.syncId)),
                selected: tracker == shown,
                onSelected: (_) => onSelected(tracker),
              ),
        ],
      ),
    );
  }
}

class MyListsScreen extends ConsumerStatefulWidget {
  const MyListsScreen({super.key});

  @override
  ConsumerState<MyListsScreen> createState() => _MyListsScreenState();
}

class _MyListsScreenState extends ConsumerState<MyListsScreen> {
  final _shelves = GlobalKey<TrackerShelvesState>();
  final _words = TextEditingController();
  bool _searching = false;
  var _query = '';

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  void _closeSearch() => setState(() {
    _searching = false;
    _query = '';
    _words.clear();
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _closeSearch();
      },
      child: KindPage(
        title: _searching ? null : l10n.my_lists,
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
                  onRefresh: () async => _shelves.currentState?.refresh(),
                ),
                IconButton(
                  tooltip: MaterialLocalizations.of(context).searchFieldLabel,
                  onPressed: () => setState(() => _searching = true),
                  icon: Icon(
                    Symbols.search_rounded,
                    color: context.shiori.color.fgMuted,
                  ),
                ),
              ],
        builder: (kind) =>
            MyListsView(itemType: kind, shelves: _shelves, query: _query),
      ),
    );
  }
}
