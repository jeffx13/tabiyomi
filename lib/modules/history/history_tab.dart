import 'package:mangayomi/modules/widgets/swipe_to_delete.dart';

import 'dart:async';

import 'package:async/async.dart' show StreamGroup;
import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/services/reader/chapter_progress.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history_filters.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/modules/activity/activity_cover.dart';
import 'package:mangayomi/modules/activity/activity_download.dart';
import 'package:mangayomi/modules/activity/activity_selection.dart';
import 'package:mangayomi/modules/title/chapter_bulk_actions.dart';
import 'package:mangayomi/modules/updates/widgets/update_menu.dart';
import 'package:mangayomi/modules/history/history_entry.dart';
import 'package:mangayomi/modules/history/history_feed.dart';
import 'package:mangayomi/modules/activity/activity_filters.dart';
import 'package:mangayomi/modules/main_view/current_kind.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:mangayomi/modules/settings/settings_pages.dart';
import 'package:mangayomi/modules/widgets/tv_row_button.dart';
import 'package:mangayomi/modules/library/providers/isar_providers.dart';
import 'package:mangayomi/providers/chapter_downloads_provider.dart';
import 'package:mangayomi/providers/downloaded_only_state_provider.dart';
import 'package:mangayomi/providers/history_filters_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/sync_progress_provider.dart';
import 'package:mangayomi/providers/sync_providers.dart';
import 'package:mangayomi/providers/today_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/reader/next_chapter.dart';
import 'package:mangayomi/services/sync_server.dart';
import 'package:mangayomi/utils/date.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/services/local_books/audio_title.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/stream_throttle.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

Future<void> confirmClearHistory(
  BuildContext context,
  List<ItemType> kinds, {
  ItemType? kind,
}) async {
  final l10n = context.l10n;
  final confirmed = await showShioriConfirm(
    context,
    title: l10n.remove_everything,
    message: kind == null
        ? l10n.remove_all_history_msg
        : l10n.remove_history_msg(kind.localized(l10n)),
    confirmLabel: l10n.remove,
    cancelLabel: l10n.cancel,
    destructive: true,
  );
  if (!confirmed) return;
  await historyRepository.takeOff([
    for (final kind in kinds) ...await historyRepository.getIdsByItemType(kind),
  ]);
}

class HistoryTab extends ConsumerStatefulWidget {
  const HistoryTab({
    required this.kinds,
    required this.query,
    this.offersUnfinished = false,
    this.onSelectionChanged,
    super.key,
  });

  final String query;
  final List<ItemType> kinds;

  final bool offersUnfinished;
  final ValueChanged<int>? onSelectionChanged;

  @override
  ConsumerState<HistoryTab> createState() => HistoryTabState();
}

class HistoryTabState extends ConsumerState<HistoryTab> with ActivitySelection {
  @override
  ValueChanged<int>? get onSelectionChanged => widget.onSelectionChanged;

  final _removed = <int>{};

  var _undoable = <int, String?>{};
  void Function()? _keep;

  HistoryFeed? _feed;
  var _stale = false;
  var _visible = true;
  var _count = historyPageSize;
  var _readQuery = '';
  HistoryFilters _readFilters = const HistoryFilters();
  List<ItemType> _readKinds = const [];

  late final StreamSubscription<void> _changes;
  StreamSubscription<void>? _reads;
  List<int> _watched = const [];

  @override
  void initState() {
    super.initState();
    _changes = rereading(
      StreamGroup.merge([
        historyRepository.watchLazy(),
        mangaRepository.watchLazy(),
      ]),
      _changed,
      pace: libraryListDelay,
    ).listen((_) {});
  }

  @override
  void dispose() {
    _keep?.call();
    if (_undoable.isNotEmpty) _takeOffRemoved();
    _changes.cancel();
    _reads?.cancel();
    super.dispose();
  }

  void _changed() {
    _stale = true;
    if (mounted && _visible) setState(() {});
  }

  HistoryFeed _read(HistoryFilters filters, {int? count}) => readHistory(
    widget.kinds,
    search: widget.query,
    filters: filters,
    count: count ?? _count,
    without: _removed,
  );

  HistoryFeed _current(HistoryFilters filters) {
    final feed = _feed;
    final asked =
        _readQuery == widget.query &&
        identical(_readFilters, filters) &&
        identical(_readKinds, widget.kinds);
    if (feed != null && !(_stale && _visible) && asked) return feed;
    _stale = false;
    if (!asked) _count = historyPageSize;
    _readQuery = widget.query;
    _readFilters = filters;
    _readKinds = widget.kinds;
    final read = _feed = _read(filters);
    final titles = {for (final line in read.lines) line.manga.id!}.toList()
      ..sort();
    if (!const ListEquality<int>().equals(titles, _watched)) {
      _watched = titles;
      _reads?.cancel();
      _reads = titles.isEmpty
          ? null
          : chapterRepository
                .watchReadChangesOf(titles)
                .listen((_) => _changed());
    }
    return read;
  }

  ItemType get _kind {
    final kind = ref.read(currentKindProvider);
    return widget.kinds.contains(kind) ? kind : widget.kinds.first;
  }

  List<HistoryLine> _picked() {
    final shown = [
      for (final line in _feed?.lines ?? const <HistoryLine>[])
        if (selected.contains(line.history.id)) line,
    ];
    final found = {for (final line in shown) line.history.id};
    return [...shown, ...historyLines(selected.difference(found))];
  }

  @override
  void selectAll() => setSelection([
    for (final line in _read(_readFilters, count: 1 << 30).lines)
      line.history.id!,
  ]);

  Chapter _opens(HistoryLine line) {
    final (:history, :chapter, :manga) = line;
    return ref.read(pickUpsProvider).after(manga, chapter..manga.value = manga);
  }

  @override
  List<ShioriBarAction> selectionActions(BuildContext context) {
    final l10n = context.l10n;
    final lines = _picked();
    final named = [
      for (final line in lines) line.chapter..manga.value = line.manga,
    ];
    final read = bulkChapterTargetReadState(named);
    final heard = lines.every((line) => isAudioTitle(line.manga));
    final kind = wordedAs(lines.map((line) => line.manga.itemType));
    return [
      ShioriBarAction(
        id: 'read',
        icon: Icon(
          read ? Symbols.done_all_rounded : Symbols.remove_done_rounded,
        ),
        label: kind.markShort(l10n, read: read, heard: heard),
        tooltip: kind.markAs(l10n, read: read, heard: heard),
        onPressed: () {
          clearSelection();
          markUpdates(this.context, kind, named, read: read, heard: heard);
        },
      ),
      ShioriBarAction(
        id: 'download',
        icon: const Icon(Symbols.download_rounded),
        label: l10n.download,
        onPressed: () {
          clearSelection();
          final next = [
            for (final (history: _, :chapter, :manga) in lines)
              if (pickUpAfter(
                    manga,
                    chapter..manga.value = manga,
                    toDownload: true,
                  )
                  case final next
                  when next.id != chapter.id ||
                      !isFinished(manga.itemType, chapter))
                next..manga.value = manga,
          ];
          if (next.isEmpty) {
            botToast(l10n.nothing_new_to_download);
            return;
          }
          downloadFromSources(this.context, next);
        },
      ),
      titlePageAction(this.context, {
        for (final line in lines) line.manga.id!,
      }, clearSelection),
      ShioriBarAction(
        id: 'remove',
        icon: const Icon(Symbols.delete_rounded),
        label: l10n.remove,
        onPressed: () {
          final ids = selected.toList();
          clearSelection();
          _remove(context.l10n, ids);
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    _visible = TickerMode.valuesOf(context).enabled;
    ref.watch(todayProvider);
    if (ref.watch(downloadedOnlyStateProvider)) {
      ref.watch(downloadedChapterIdsProvider);
    }
    ref.watch(currentKindProvider);
    final filters = ref.watch(historyFiltersProvider);
    final feed = _current(filters);
    final sync = ref.watch(synchingProvider(syncId: 1));
    final list = _list(context, l10n, filters, feed);
    return Column(
      children: [
        if (sync.stuck(DateTime.now())) _syncTrouble(context, l10n, sync),
        if (filters.isOn)
          ActivityFilterChips(
            filters,
            offersUnfinished: widget.offersUnfinished,
            onChanged: ref.read(historyFiltersProvider.notifier).set,
          ),
        Expanded(
          child: sync.syncOn && sync.isConnected
              ? RefreshIndicator(onRefresh: _syncNow, child: list)
              : list,
        ),
      ],
    );
  }

  Widget _syncTrouble(
    BuildContext context,
    AppLocalizations l10n,
    SyncPreference sync,
  ) => ShioriSettingRow(
    icon: Symbols.sync_problem_rounded,
    title: l10n.history_sync_trouble(
      dateFormat(
        '${sync.failingSince}',
        ref: ref,
        context: context,
        useRelativeTimesTamps: false,
      ),
    ),
    arrow: true,
    onTap: () => context.push(
      SettingsPage.backup.route,
      extra: const SettingsTarget(tab: SettingsTab.sync),
    ),
  );

  Future<void> _syncNow() async {
    if (ref.read(syncProgressProvider(syncId: 1)).active) return;
    await ref
        .read(syncServerProvider(syncId: 1).notifier)
        .startSync(context.l10n, false);
  }

  Widget _empty(Widget child) => CustomScrollView(
    physics: const AlwaysScrollableScrollPhysics(),
    slivers: [SliverFillRemaining(hasScrollBody: false, child: child)],
  );

  Widget _list(
    BuildContext context,
    AppLocalizations l10n,
    HistoryFilters filters,
    HistoryFeed feed,
  ) {
    if (feed.lines.isEmpty) {
      if (filters.isOn && feed.any) {
        return _empty(
          ShioriEmptyState(
            mood: ShioriMood.searching,
            title: l10n.no_result,
            actionLabel: l10n.reset,
            onAction: () => ref
                .read(historyFiltersProvider.notifier)
                .set(const HistoryFilters()),
          ),
        );
      }
      if (widget.query.isNotEmpty) {
        return _empty(
          ShioriEmptyState(
            mood: ShioriMood.searching,
            title: l10n.no_result,
            actionLabel: widget.kinds.length > 1
                ? l10n.search_all_kind_sources(_kind.localized(l10n))
                : l10n.creator_search_all,
            onAction: () =>
                context.push('/globalSearch', extra: (widget.query, _kind)),
          ),
        );
      }
      return _empty(
        ShioriEmptyState(
          mood: ShioriMood.asleep,
          title: wordedAs(widget.kinds) == ItemType.anime
              ? l10n.nothing_watched_recently
              : l10n.nothing_read_recently,
          actionLabel: l10n.library,
          onAction: () => context.go(libraryRouteFor(_kind)),
        ),
      );
    }
    final items = <Object>[];
    DateTime? day;
    for (final line in feed.lines) {
      final at = DateTime.fromMillisecondsSinceEpoch(
        int.parse(line.history.date!),
      );
      final date = DateTime(at.year, at.month, at.day);
      if (date != day) items.add(day = date);
      items.add(line);
    }
    return CustomScrollView(
      key: ValueKey(widget.kinds),
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: pageBottomInsets(context),
          sliver: SliverList.builder(
            itemCount: items.length + (feed.more ? 1 : 0),
            itemBuilder: (context, index) {
              if (index == items.length) return _more();
              return switch (items[index]) {
                final DateTime date => ShioriSectionHeader(
                  overline: true,
                  title: dateFormat(
                    null,
                    context: context,
                    stringDate: '$date',
                    ref: ref,
                  ),
                ),
                final line => _line(context, l10n, line as HistoryLine),
              };
            },
          ),
        ),
      ],
    );
  }

  Widget _more() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !(_feed?.more ?? false)) return;
      setState(() {
        _count = _feed!.lines.length + historyPageSize;
        _feed = null;
      });
    });
    return const Padding(
      padding: EdgeInsets.all(ShioriSpace.s16),
      child: Center(child: ShioriLoading.inline()),
    );
  }

  Widget _line(BuildContext context, AppLocalizations l10n, HistoryLine line) {
    final (:history, :chapter, :manga) = line;
    final id = history.id!;
    final next = _opens(line);
    void open() => pushMangaReaderView(
      context: context,
      chapter: next..manga.value = manga,
    );
    final selecting = selected.isNotEmpty;
    final picked = selected.contains(id);
    final mixed = widget.kinds.length > 1;
    Widget row({
      VoidCallback? onTap,
      VoidCallback? onLongPress,
      VoidCallback? onCover,
    }) => ShioriListRow(
      leading: ActivityCover(manga, chosen: picked, onTap: onCover),
      title: manga.name!,
      titleMaxLines: 2,
      subtitleIcon: mixed ? manga.itemType.symbol : null,
      subtitle: [
        if (mixed) manga.itemType.localized(l10n),
        historyLine(
          manga,
          chapter,
          next,
          l10n,
          over:
              manga.status == Status.completed &&
              manga.unreadChaptersCount(settingsRepository.current) == 0,
        ),
      ].join(' · '),
      progress: isFinished(manga.itemType, chapter)
          ? null
          : shareDone(manga.itemType, chapter),
      selected: picked,
      onTap: onTap,
      onLongPress: onLongPress,
      onSecondaryTap: onLongPress,
    );
    if (isTv) {
      void menu() => _menu(l10n, manga, id);
      return CallbackShortcuts(
        key: ValueKey(id),
        bindings: {const SingleActivator(LogicalKeyboardKey.contextMenu): menu},
        child: TvListRow(
          children: [
            Expanded(
              child: TvRowButton(onTap: open, onLongPress: menu, child: row()),
            ),
          ],
        ),
      );
    }
    return SwipeToDelete(
      key: ValueKey(id),
      enabled: !selecting,
      onDelete: () => _remove(l10n, [id]),
      child: row(
        onTap: selecting ? () => toggle([id]) : open,
        onLongPress: () => toggle([id]),
        onCover: selecting
            ? null
            : () => context.push('/manga-reader/detail', extra: manga.id),
      ),
    );
  }

  void _menu(AppLocalizations l10n, Manga manga, int id) =>
      showShioriSheet<void>(
        context,
        title: manga.name,
        builder: (context) => ShioriSettingRow(
          autofocus: true,
          icon: Symbols.delete_rounded,
          title: l10n.remove,
          onTap: () {
            Navigator.pop(context);
            _remove(l10n, [id]);
          },
        ),
      );

  void _remove(AppLocalizations l10n, List<int> ids) {
    if (ids.isEmpty) return;
    _keep?.call();
    _undoable = {..._undoable, ...historyRepository.datesOf(ids)};
    final all = [..._undoable.keys];
    setState(() {
      _removed.addAll(ids);
      _feed = null;
    });
    _keep = toastWithUndo(
      l10n.history_lines_removed(all.length),
      act: _takeOffRemoved,
      undo: () {
        _keep = null;
        _undoable = {};
        _removed.removeAll(all);
        _changed();
      },
    );
  }

  Future<void> _takeOffRemoved() async {
    _keep = null;
    final removed = _undoable;
    _undoable = {};
    await historyRepository.takeOffUnchanged(removed);
    _removed.removeAll(removed.keys);
    _changed();
  }
}
