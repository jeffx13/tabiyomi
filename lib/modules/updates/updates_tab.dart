import 'package:collection/collection.dart';
import 'package:mangayomi/models/history_filters.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/modules/activity/activity_cover.dart';
import 'package:mangayomi/modules/activity/activity_download.dart';
import 'package:mangayomi/modules/activity/activity_filters.dart';
import 'package:mangayomi/modules/activity/activity_selection.dart';
import 'package:mangayomi/modules/library/providers/library_settings_provider.dart';
import 'package:mangayomi/modules/main_view/current_kind.dart';
import 'package:mangayomi/modules/title/chapter_bulk_actions.dart';
import 'package:mangayomi/modules/updates/providers/new_updates_provider.dart';
import 'package:mangayomi/modules/updates/widgets/update_menu.dart';
import 'package:mangayomi/modules/updates/widgets/updates_line.dart';
import 'package:mangayomi/modules/widgets/bottom_select_bar.dart';
import 'package:mangayomi/providers/downloaded_only_state_provider.dart';
import 'package:mangayomi/providers/history_filters_state_provider.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/models/update.dart';

import 'dart:async';

import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/providers/incognito_mode_state_provider.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/services/reader/locked_chapters.dart';
import 'package:mangayomi/services/reader/next_chapter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/widgets/custom_sliver_grouped_list_view.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/update_repository.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/installed_sources_provider.dart';
import 'package:mangayomi/modules/updates/providers/updates_last_seen_provider.dart';
import 'package:mangayomi/modules/updates/widgets/new_chapters_offer.dart';
import 'package:mangayomi/modules/updates/widgets/series_updates.dart';
import 'package:mangayomi/modules/updates/widgets/update_chapter_list_tile_widget.dart';
import 'package:mangayomi/modules/history/providers/isar_providers.dart';
import 'package:mangayomi/modules/library/widgets/library_update_runner.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/today_provider.dart';
import 'package:mangayomi/utils/date.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/providers/chapter_downloads_provider.dart';
import 'package:shiori/shiori.dart';
import 'package:go_router/go_router.dart';

Future<void> updateKinds(BuildContext context, List<ItemType> kinds) async {
  final titles = [
    for (final kind in kinds)
      ...await mangaRepository.getFavoritesNonLocalArchiveByItemType(kind),
  ];
  if (!context.mounted) return;
  await updateLibrary(
    context: context,
    mangaList: titles,
    kinds: {...kinds},
    wholeLibrary: true,
  );
}

Future<void> confirmClearUpdates(
  BuildContext context,
  List<ItemType> kinds, {
  ItemType? kind,
}) async {
  final l10n = context.l10n;
  final confirmed = await showShioriConfirm(
    context,
    title: l10n.remove_everything,
    message: kind == null
        ? l10n.remove_all_updates_msg
        : l10n.remove_updates_msg(kind.localized(l10n)),
    confirmLabel: l10n.remove,
    cancelLabel: l10n.cancel,
    destructive: true,
  );
  if (!confirmed) return;
  final ids = [
    for (final kind in kinds) ...await updateRepository.getIdsByItemType(kind),
  ];
  if (ids.isNotEmpty) await updateRepository.deleteAll(ids);
}

Chapter chapterToRead(
  Manga manga,
  List<Chapter> found, {
  required bool incognito,
}) {
  final next = openingChapterFor(manga, incognito: incognito, unreadOnly: true);
  if (next != null) return next;
  final inOrder = inReadingOrder(manga, found);
  return inOrder.firstWhere(
    (c) => !(c.isRead ?? false),
    orElse: () => inOrder.first,
  );
}

Set<String> updateSources(List<ItemType> kinds) => {
  for (final kind in kinds)
    for (final manga
        in mangaRepository
            .getAllByIds(updateRepository.mangaIdsByItemType(kind).toList())
            .nonNulls)
      if (manga.source?.isNotEmpty ?? false) manga.source!,
};

Iterable<Update> filterUpdates(List<Update> updates, HistoryFilters filters) {
  if (!filters.isOn) return updates;
  final sources = filters.sources.isEmpty
      ? null
      : {
          for (final manga
              in mangaRepository
                  .getAllByIds({for (final u in updates) ?u.mangaId}.toList())
                  .nonNulls)
            if (filters.sources.contains(manga.source)) manga.id,
        };
  return updates.where((u) {
    if (sources != null && !sources.contains(u.mangaId)) return false;
    if (filters.unfinished == 0) return true;
    if (!u.chapter.isLoaded) u.chapter.loadSync();
    final chapter = u.chapter.value;
    return chapter != null && !(chapter.isRead ?? false);
  });
}

class UpdateTab extends ConsumerStatefulWidget {
  final String query;
  final List<ItemType> kinds;

  final VoidCallback onRefresh;
  final ValueChanged<int>? onSelectionChanged;
  const UpdateTab({
    required this.kinds,
    required this.query,
    required this.onRefresh,
    this.onSelectionChanged,
    super.key,
  });

  @override
  ConsumerState<UpdateTab> createState() => UpdateTabState();
}

class UpdateTabState extends ConsumerState<UpdateTab> with ActivitySelection {
  @override
  ValueChanged<int>? get onSelectionChanged => widget.onSelectionChanged;

  final _waiting = <int>{};
  void Function()? _keep;

  int? _since;
  var _newOpen = false;
  static const _newFolded = 4;

  Iterable<Update> _all = const [];

  List<List<Update>> _ofKinds = const [];
  List<Update> _together = const [];

  /// Paged, each row loads its chapter and is never freed
  var _shown = _page;
  static const _page = 500;

  final _toRead = <(int, String), (String, Chapter)>{};
  var _stale = false;
  var _visible = true;

  @visibleForTesting
  var lookups = 0;

  late final List<StreamSubscription<void>> _changes;

  @override
  void initState() {
    super.initState();
    void forget(void _) {
      _stale = true;
      if (mounted && _visible) setState(() {});
    }

    _changes = [
      historyRepository.watchLazy().listen(forget),
      chapterRepository.watchReadChanges().listen(forget),
    ];
  }

  @override
  void dispose() {
    _keep?.call();
    if (_waiting.isNotEmpty) _deleteRemoved();
    for (final changes in _changes) {
      changes.cancel();
    }
    super.dispose();
  }

  Chapter _next(Manga manga, List<Chapter> found, String day, String asked) {
    final from =
        '$asked ${[for (final c in found) '${c.id}${c.isRead}'].join(' ')}';
    final known = _toRead[(manga.id!, day)];
    if (known != null && known.$1 == from) return known.$2;
    lookups++;
    final next = chapterToRead(
      manga,
      found,
      incognito: ref.read(incognitoModeStateProvider),
    );
    _toRead[(manga.id!, day)] = (from, next);
    return next;
  }

  void catchUp() {
    final seen = ref.read(updatesLastSeenStateProvider);
    if (_since == seen) return;
    setState(() {
      _since = seen;
      _newOpen = false;
    });
  }

  void _clearNew(AppLocalizations l10n) {
    final container = ProviderScope.containerOf(context, listen: false);
    void seenUntil(int at) {
      container.read(updatesLastSeenStateProvider.notifier).seenUntil(at);
      if (mounted) catchUp();
    }

    final before = container.read(updatesLastSeenStateProvider);
    final count = container.read(newUpdatesProvider).values.sum;
    seenUntil(DateTime.now().millisecondsSinceEpoch);
    toastWithUndo(
      l10n.n_cleared(count),
      act: () {},
      undo: () => seenUntil(before),
    );
  }

  /// Dates are millisecond strings, compared as text
  List<Update> _merged(List<List<Update>> lists) {
    if (lists.length == 1) return lists.single;
    if (!const ListEquality<List<Update>>(IdentityEquality())
        .equals(lists, _ofKinds)) {
      _ofKinds = lists;
      _together = [for (final list in lists) ...list]
        ..sort((a, b) => (b.date ?? '').compareTo(a.date ?? ''));
    }
    return _together;
  }

  ItemType get _kind {
    final kind = ref.read(currentKindProvider);
    return widget.kinds.contains(kind) ? kind : widget.kinds.first;
  }

  static ItemType _wordsOf(Iterable<Chapter> chapters) => wordedAs(
    mangaRepository
        .getAllByIds({for (final c in chapters) ?c.mangaId}.toList())
        .nonNulls
        .map((manga) => manga.itemType),
  );

  static String _dayOf(Update update) => DateUtils.dateOnly(
    DateTime.fromMillisecondsSinceEpoch(int.parse(update.date!)),
  ).toString();

  List<Chapter> _unreadOf(Iterable<Update> all, String day, Set<int> news) =>
      chapterRepository
          .getAllByIds([
            for (final update in all)
              if (_dayOf(update) == day && !news.contains(update.id))
                ?(update.chapter..loadSync()).value?.id,
          ])
          .nonNulls
          .where((c) => !(c.isRead ?? false))
          .toList();

  Chapter? _chapterOf(Update update) => (update.chapter..loadSync()).value;

  @override
  void selectAll() => setSelection([
    for (final update in _all)
      if (_chapterOf(update) case final chapter? when lockOf(chapter) == null)
        chapter.id!,
  ]);

  @override
  List<ShioriBarAction> selectionActions(BuildContext context) {
    final l10n = context.l10n;
    final chapters = chapterRepository
        .getAllByIds(selected.toList())
        .nonNulls
        .toList();
    final read = bulkChapterTargetReadState(chapters);
    final kind = _wordsOf(chapters);
    final bookmarked =
        chapters.isNotEmpty && chapters.every((c) => c.isBookmarked ?? false);
    void done() => clearSelection();
    return [
      ShioriBarAction(
        id: 'read',
        icon: Icon(
          read ? Symbols.done_all_rounded : Symbols.remove_done_rounded,
        ),
        label: kind.markShort(l10n, read: read),
        tooltip: kind.markAs(l10n, read: read),
        onPressed: () {
          done();
          markUpdates(this.context, kind, chapters, read: read);
        },
      ),
      ShioriBarAction(
        id: 'download',
        icon: const Icon(Symbols.download_rounded),
        label: l10n.download,
        onPressed: () {
          done();
          downloadFromSources(this.context, chapters);
        },
      ),
      ShioriBarAction(
        id: 'bookmark',
        icon: Icon(
          bookmarked
              ? Symbols.bookmark_remove_rounded
              : Symbols.bookmark_add_rounded,
        ),
        label: bookmarked ? l10n.remove_bookmark : l10n.bookmark,
        onPressed: () {
          done();
          for (final chapter in chapters) {
            chapter.setBookmarked(!bookmarked);
            chapterRepository.setBookmarked(chapter.id!, !bookmarked);
          }
          setState(() {});
        },
      ),
      titlePageAction(this.context, {
        for (final chapter in chapters) ?chapter.mangaId,
      }, done),
      ShioriBarAction(
        id: 'remove',
        icon: const Icon(Symbols.delete_rounded),
        label: l10n.remove,
        onPressed: () {
          final ids = [
            for (final update in _all)
              if (selected.contains(_chapterOf(update)?.id)) update.id!,
          ];
          done();
          _remove(l10n, ids);
        },
      ),
    ];
  }

  void _remove(AppLocalizations l10n, List<int> ids) {
    if (ids.isEmpty) return;
    _keep?.call();
    _waiting.addAll(ids);
    final gone = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(removedUpdatesProvider.notifier)..add(ids);
    _keep = toastWithUndo(
      l10n.updates_removed(_waiting.length),
      act: _deleteRemoved,
      undo: () {
        _keep = null;
        final back = {..._waiting};
        _waiting.clear();
        gone.remove(back);
      },
    );
  }

  Future<void> _deleteRemoved() {
    _keep = null;
    final ids = [..._waiting];
    _waiting.clear();
    return updateRepository.deleteAll(ids);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = l10nLocalizations(context)!;
    final before = _visible;
    _visible = TickerMode.valuesOf(context).enabled;
    if (_visible && !before) _since = null;
    ref.watch(todayProvider);
    if (_stale && _visible) {
      _stale = false;
      _toRead.clear();
    }
    final seen = ref.watch(updatesLastSeenStateProvider);
    if (!_visible && _since != seen) _newOpen = false;
    final since = _since = _visible ? _since ?? seen : seen;
    final lists = [
      for (final kind in widget.kinds)
        getAllUpdateStreamProvider(itemType: kind, search: widget.query),
    ];
    final updates = [for (final list in lists) ref.watch(list)];
    final sources =
        ref.watch(installedSourcesProvider).asData?.value ?? const <Source>[];
    final onDevice = ref.watch(downloadedOnlyStateProvider)
        ? ref.watch(downloadedChapterIdsProvider).value
        : null;
    final asked =
        '${ref.watch(incognitoModeStateProvider)} '
        '${ref.watch(updatesRuleProvider)} ${identityHashCode(onDevice)} '
        '${ref.watch(chapterFiltersProvider)}';
    final filters = ref.watch(updatesFiltersProvider);
    final mixed = widget.kinds.length > 1;
    ref.watch(currentKindProvider);
    final removed = ref.watch(removedUpdatesProvider);
    List<Widget> head({bool news = false}) => [
      SliverToBoxAdapter(
        child: OffWhileSelecting(
          selecting: selected.isNotEmpty,
          child: Column(
            children: [
              NewChaptersOffer(kind: wordedAs(widget.kinds)),
              UpdatesLine(
                kinds: widget.kinds,
                onlyTrouble: news,
                onCheck: () =>
                    updateKinds(context, ref.read(visibleKindsProvider)),
              ),
            ],
          ),
        ),
      ),
      if (filters.isOn)
        SliverToBoxAdapter(
          child: ActivityFilterChips(
            filters,
            updates: true,
            onChanged: ref.read(updatesFiltersProvider.notifier).set,
          ),
        ),
    ];
    final failed = updates.firstWhereOrNull((list) => list.hasError);
    if (failed != null) {
      return ErrorState(
        detail: failed.error,
        onRetry: () => lists.forEach(ref.invalidate),
      );
    }
    if (updates.every((list) => list.hasValue)) {
      final every = _merged([for (final list in updates) list.requireValue]);
      final all = filterUpdates(
        removed.isEmpty
            ? every
            : [
                for (final u in every)
                  if (!removed.contains(u.id)) u,
              ],
        filters,
      );
      final entries = all.take(_shown).toList();
      final more = all.skip(_shown).isNotEmpty;
      _all = all;
      final chapterByUpdateId = <int, Chapter>{};
      for (final e in entries) {
        if (!e.chapter.isLoaded) e.chapter.loadSync();
        final c = e.chapter.value;
        if (c != null) chapterByUpdateId[e.id!] = c;
      }
      final mangaIds = chapterByUpdateId.values
          .map((c) => c.mangaId)
          .whereType<int>()
          .toSet()
          .toList();
      final mangaById = {
        for (final m in mangaRepository.getAllByIds(mangaIds).nonNulls)
          m.id!: m,
      };

      // A deleted chapter or title leaves a grey box in release builds
      final resolved = entries.where((e) {
        final chapter = chapterByUpdateId[e.id];
        return chapter != null && mangaById.containsKey(chapter.mangaId);
      }).toList();

      int? titleOf(Update u) => chapterByUpdateId[u.id]?.mangaId;
      final news =
          groupUpdatesBySeries(
              resolved
                  .where((u) => (int.tryParse(u.date ?? '') ?? 0) > since)
                  .toList(),
              mangaIdOf: titleOf,
              dayOf: (_) => '',
            )
            ..removeWhere(
              (title) => title.updates.every(
                (u) => chapterByUpdateId[u.id]!.isRead ?? false,
              ),
            )
            ..sort((a, b) => b.latest.compareTo(a.latest));
      final newIds = {
        for (final title in news)
          for (final u in title.updates) u.id!,
      };
      final groups = groupUpdatesBySeries(
        resolved.where((u) => !newIds.contains(u.id)).toList(),
        mangaIdOf: titleOf,
        dayOf: _dayOf,
      );
      Widget tile(SeriesDayUpdates element, {bool isNew = false}) {
        final manga = mangaById[element.mangaId]!;
        final chapters = [
          for (final u in element.updates) chapterByUpdateId[u.id]!,
        ];
        final next = _next(manga, chapters, element.day, asked);
        final picks = isTv ? null : UpdatePicks(selected, toggle);
        return chapters.length == 1
            ? UpdateChapterListTileWidget(
                chapter: chapters.single,
                manga: manga,
                opens: next,
                namesKind: mixed,
                picks: picks,
              )
            : SeriesUpdatesTile(
                key: ValueKey('${element.mangaId}-${element.day}'),
                manga: manga,
                chapters: chapters,
                opens: next,
                isNew: isNew,
                namesKind: mixed,
                picks: picks,
              );
      }

      final folds = !_newOpen && news.length > _newFolded + 1;
      final newShown = folds ? _newFolded : news.length;
      if (resolved.isNotEmpty) {
        return RefreshIndicator(
          onRefresh: () async => widget.onRefresh(),
          child: CustomScrollView(
            key: ValueKey(widget.kinds),
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              ...head(news: news.isNotEmpty),
              if (news.isNotEmpty)
                SliverList.builder(
                  itemCount: 1 + newShown + (folds ? 1 : 0),
                  findChildIndexCallback: (key) {
                    final at = news.indexWhere(
                      (t) => key == ValueKey('${t.mangaId}-${t.day}'),
                    );
                    return at < 0 || at >= newShown ? null : at + 1;
                  },
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return OffWhileSelecting(
                        selecting: selected.isNotEmpty,
                        child: ShioriSectionHeader(
                          overline: true,
                          title: l10n.new_updates,
                          actionLabel: l10n.clear_new,
                          onAction: () => _clearNew(l10n),
                        ),
                      );
                    }
                    if (index <= newShown) {
                      return tile(news[index - 1], isNew: true);
                    }
                    return MoreTitles(
                      news.length - _newFolded,
                      onOpen: () => setState(() => _newOpen = true),
                    );
                  },
                ),
              CustomSliverGroupedListView<SeriesDayUpdates, String>(
                elements: groups,
                groupBy: (element) => element.day,
                groupSeparatorBuilder: (String groupByValue) {
                  final unread = [
                    for (final g in groups)
                      if (g.day == groupByValue)
                        for (final u in g.updates)
                          if (chapterByUpdateId[u.id] case final chapter?
                              when !(chapter.isRead ?? false))
                            chapter,
                  ];
                  final day = [
                    for (final c in unread)
                      if (hasInstalledSource(sources, mangaById[c.mangaId]!)) c,
                  ];
                  final wording = wordedAs([
                    for (final c in unread) mangaById[c.mangaId]!.itemType,
                  ]);
                  return Consumer(
                    builder: (context, ref, _) {
                      final downloaded =
                          ref
                              .watch(downloadedChapterIdsProvider)
                              .asData
                              ?.value ??
                          const <int>{};
                      final canDownload =
                          !isTv &&
                          ref.watch(
                            pendingDownloadsProvider.select(
                              (pending) => day.any(
                                (c) =>
                                    c.locked == null &&
                                    !downloaded.contains(c.id) &&
                                    needsDownload(pending.asData?.value[c.id]),
                              ),
                            ),
                          );
                      final header = ShioriSectionHeader(
                        overline: true,
                        title: dateFormat(
                          null,
                          context: context,
                          stringDate: groupByValue,
                          ref: ref,
                        ),
                        actionLabel: canDownload ? l10n.download_all : null,
                        onAction: canDownload
                            ? () => downloadFromSources(
                                this.context,
                                _unreadOf(all, groupByValue, newIds),
                              )
                            : null,
                        trailing: unread.isEmpty
                            ? null
                            : IconButton(
                                tooltip: wording.markAll(l10n),
                                onPressed: () => markUpdates(
                                  this.context,
                                  wording,
                                  _unreadOf(all, groupByValue, newIds),
                                  read: true,
                                ),
                                icon: const Icon(Symbols.done_all_rounded),
                              ),
                      );
                      return OffWhileSelecting(
                        selecting: selected.isNotEmpty,
                        child: header,
                      );
                    },
                  );
                },
                itemBuilder: (context, element) => tile(element),
                itemComparator: (item1, item2) =>
                    item1.latest.compareTo(item2.latest),
                order: GroupedListOrder.DESC,
              ),
              if (more)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(ShioriSpace.s16),
                    child: Center(
                      child: ShioriButton.secondary(
                        label: l10n.load_more,
                        icon: Symbols.expand_more_rounded,
                        onPressed: () => setState(() => _shown += _page),
                      ),
                    ),
                  ),
                ),
              SliverPadding(
                padding: pageBottomInsets(context),
                sliver: const SliverToBoxAdapter(child: SizedBox()),
              ),
            ],
          ),
        );
      }
      return RefreshIndicator(
        onRefresh: () async => widget.onRefresh(),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            ...head(),
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: pageBottomInsets(context),
                child: filters.isOn && every.isNotEmpty
                    ? ShioriEmptyState(
                        mood: ShioriMood.searching,
                        title: l10n.no_result,
                        actionLabel: l10n.reset,
                        onAction: () => ref
                            .read(updatesFiltersProvider.notifier)
                            .set(const HistoryFilters()),
                      )
                    : widget.query.isNotEmpty
                    ? ShioriEmptyState(
                        mood: ShioriMood.searching,
                        title: l10n.no_result,
                        actionLabel: mixed
                            ? l10n.search_all_kind_sources(
                                _kind.localized(l10n),
                              )
                            : l10n.creator_search_all,
                        onAction: () => context.push(
                          '/globalSearch',
                          extra: (widget.query, _kind),
                        ),
                      )
                    : ShioriEmptyState(
                        mood: ShioriMood.asleep,
                        title: l10n.no_recent_updates,
                      ),
              ),
            ),
          ],
        ),
      );
    }
    return ShioriLoadingRegion(
      label: l10n.loading,
      child: CustomScrollView(
        physics: const NeverScrollableScrollPhysics(),
        slivers: [
          ...head(),
          SliverList.list(
            children: [for (var i = 0; i < 8; i++) const ShioriSkeletonRow()],
          ),
        ],
      ),
    );
  }
}

class MoreTitles extends StatelessWidget {
  const MoreTitles(this.count, {super.key, required this.onOpen});

  final int count;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    return InkWell(
      onTap: onOpen,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: tokens.density.minTarget),
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start:
                ShioriSpace.s16 +
                ActivityCover.heightIn(context) * coverAspect +
                ShioriSpace.s12,
            end: ShioriSpace.s16,
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              context.l10n.n_more_titles(count),
              style: tokens.text.row.copyWith(
                color: tokens.color.fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
