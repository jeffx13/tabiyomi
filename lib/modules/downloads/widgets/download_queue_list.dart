import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/modules/downloads/providers/queued_titles.dart';
import 'package:mangayomi/modules/downloads/widgets/failed_downloads.dart';
import 'package:mangayomi/modules/downloads/widgets/queue_rows.dart';
import 'package:mangayomi/modules/more/data_and_storage/downloads_by_title_screen.dart';
import 'package:mangayomi/modules/settings/downloads/widgets/download_limit_rows.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/download_manager/download_limits.dart';
import 'package:mangayomi/services/download_manager/download_queue_order.dart';
import 'package:mangayomi/services/downloads_by_title.dart';
import 'package:mangayomi/utils/file_size.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

enum _Part { row, buttons, chapter, more }

typedef _Line = ({_Part part, QueuedTitle title, QueuedChapter? download});

class DownloadQueueList extends ConsumerStatefulWidget {
  const DownloadQueueList({super.key, required this.shown, required this.all});

  final List<QueuedTitle> shown;
  final List<QueuedTitle> all;

  @override
  ConsumerState<DownloadQueueList> createState() => _DownloadQueueListState();
}

class _DownloadQueueListState extends ConsumerState<DownloadQueueList> {
  final _open = <int>{}, _whole = <int>{};

  int? _lifted;

  List<QueuedTitle>? _moved;

  @override
  void didUpdateWidget(DownloadQueueList oldWidget) {
    super.didUpdateWidget(oldWidget);
    _moved = null;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.shown.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: ShioriEmptyState(
          mood: ShioriMood.asleep,
          title: context.l10n.download_queue_empty,
          message: context.l10n.no_downloads_hint,
        ),
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge([
        downloadsPaused,
        scheduledDownloads,
        runningDownloads,
        downloadWait,
        downloadHold,
      ]),
      builder: (context, _) {
        final lines = _lines();
        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(child: _head(context)),
            SliverToBoxAdapter(child: FailedDownloads(widget.shown)),
            SliverReorderableList(
              itemCount: lines.length,
              proxyDecorator: (child, _, _) =>
                  Material(color: context.shiori.color.ink2, child: child),
              onReorderStart: (index) => _lifted = index,
              onReorderEnd: (index) {
                if (index != _lifted) return;
                QueuedTitleActions(context, lines[index].title).menu();
              },
              onReorderItem: (from, to) => _move(lines, from, to),
              itemBuilder: (context, index) => _line(lines[index], index),
            ),
          ],
        );
      },
    );
  }

  List<_Line> _lines() => [
    for (final title in _moved ?? widget.shown) ...[
      (part: _Part.row, title: title, download: null),
      if (_open.contains(title.manga.id)) ...[
        (part: _Part.buttons, title: title, download: null),
        for (final download
            in _whole.contains(title.manga.id)
                ? title.asListed
                : title.asListed.take(shownAtFirst))
          (part: _Part.chapter, title: title, download: download),
        if (title.downloads.length > shownAtFirst &&
            !_whole.contains(title.manga.id))
          (part: _Part.more, title: title, download: null),
      ],
    ],
  ];

  static const _wordsAt =
      ShioriSpace.s16 + DownloadsCover.width + ShioriSpace.s12;

  Widget _line(_Line line, int index) {
    final (:part, :title, :download) = line;
    final id = title.manga.id!;
    final key = ValueKey((id, part, download?.record.id));
    void menu() => QueuedTitleActions(context, title).menu();
    switch (part) {
      case _Part.row:
        final row = QueuedTitleRow(
          title: title,
          open: _open.contains(id),
          onTap: () => setState(() {
            if (!_open.remove(id)) _open.add(id);
            _whole.remove(id);
          }),
          onLongPress: isTv ? menu : null,
          onSecondaryTap: menu,
        );
        return isTv
            ? KeyedSubtree(key: key, child: row)
            : ReorderableDelayedDragStartListener(
                key: key,
                index: index,
                child: row,
              );
      case _Part.buttons:
        return Padding(
          key: key,
          padding: const EdgeInsets.symmetric(
            horizontal: ShioriSpace.s16,
            vertical: ShioriSpace.s4,
          ),
          child: QueuedTitleButtons(title),
        );
      case _Part.chapter:
        return QueuedChapterRow(
          key: key,
          manga: title.manga,
          download: download!,
          start: _wordsAt,
        );
      case _Part.more:
        return ShowMoreRow(
          key: key,
          count: title.downloads.length - shownAtFirst,
          start: _wordsAt,
          onTap: () => setState(() => _whole.add(id)),
        );
    }
  }

  void _move(List<_Line> lines, int from, int to) {
    final moved = [...lines];
    moved.insert(to, moved.removeAt(from));
    final shown = [
      for (final line in moved)
        if (line.part == _Part.row) line.title,
    ];
    setState(() => _moved = shown);
    final next = shown.iterator;
    unawaited(
      DownloadQueueOrder.setOrder([
        for (final title in widget.all)
          if (!widget.shown.contains(title))
            ...title.ids
          else if (next.moveNext())
            ...next.current.ids,
      ]),
    );
  }

  Widget _head(BuildContext context) {
    final l10n = context.l10n;
    final states = statesOf([
      for (final title in widget.shown) ...title.downloads,
    ]);
    final paused = states[DownloadState.paused] ?? const [];
    final left = states.entries
        .where((state) => state.key != DownloadState.failed)
        .fold(0, (n, state) => n + state.value.length);
    if (left == 0) return const SizedBox.shrink();
    final goes = !downloadsPaused.value && paused.length < left;
    final wait = downloadWait.value;
    final now = switch (wait) {
      _ when !goes => l10n.paused,
      DownloadWait.wifi => l10n.waiting_for_wifi,
      DownloadWait.network => l10n.waiting_for_network,
      null when states.containsKey(DownloadState.running) =>
        l10n.background_downloading,
      null => l10n.waiting,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ShioriSectionHeader(
          overline: true,
          title: downloadsPaused.value && pausedByFullStorage
              ? l10n.downloads_disk_full
              : '$now · ${l10n.n_left(left)}',
          trailing: IconButton(
            tooltip: goes ? l10n.pause : l10n.resume_all_downloads,
            onPressed: goes ? pauseDownloads : () => _resume(paused),
            icon: Icon(
              goes ? Symbols.pause_rounded : Symbols.play_arrow_rounded,
              fill: 1,
            ),
          ),
        ),
        if (goes && wait == DownloadWait.wifi)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ShioriSpace.s16,
              0,
              ShioriSpace.s16,
              ShioriSpace.s8,
            ),
            child: ShioriButton.secondary(
              icon: Symbols.signal_cellular_alt_rounded,
              label: l10n.use_mobile_data,
              onPressed: () => allowMobileData(
                ProviderScope.containerOf(context, listen: false),
              ),
            ),
          ),
        _LimitNote(states[DownloadState.waiting] ?? const []),
      ],
    );
  }

  void _resume(List<QueuedChapter> paused) {
    final container = ProviderScope.containerOf(context, listen: false);
    final alone = [
      for (final download in paused)
        if (download.record.paused ?? false) download.chapter,
    ];
    if (downloadsPaused.value) {
      BackgroundWork.startedByPerson(BackgroundWorkKind.download);
      resumeDownloads(container);
      if (alone.length < paused.length) return;
    }
    unawaited(askAgain(container, alone));
  }
}

class ShowMoreRow extends StatelessWidget {
  const ShowMoreRow({
    super.key,
    required this.count,
    required this.start,
    required this.onTap,
  });

  final int count;

  final double start;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: tokens.density.minTarget),
        alignment: AlignmentDirectional.centerStart,
        padding: EdgeInsetsDirectional.only(start: start, end: ShioriSpace.s16),
        child: Text(
          context.l10n.show_n_more(count),
          style: tokens.text.row.copyWith(
            color: tokens.color.fg,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _LimitNote extends ConsumerWidget {
  const _LimitNote(this.waiting);

  final List<QueuedChapter> waiting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hold = downloadHold.value;
    final held = waiting
        .where(
          (download) =>
              download.record.byItself == true &&
              !isDownloadScheduled(download.record.id),
        )
        .length;
    if (hold == null || held == 0) return const SizedBox.shrink();
    final l10n = context.l10n;
    final tokens = context.shiori;
    final settings = settingsRepository.current;
    final (from, to) = downloadHours(settings);
    String clock(int minute) =>
        TimeOfDay(hour: minute ~/ 60, minute: minute % 60).format(context);
    final (:titles, :found) = ref.watch(downloadsByTitleProvider);
    final read = [
      for (final title in titles ?? const <DownloadedTitle>[])
        ...title.chapters.where(isDoneWith),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ShioriSpace.s16,
        0,
        ShioriSpace.s16,
        ShioriSpace.s12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: ShioriSpace.s8,
        children: [
          Text(switch (hold) {
            DownloadHold.room => l10n.download_room_reached(
              downloadRoom(settings).formattedFileSize(),
              held,
            ),
            DownloadHold.hours => l10n.download_hours_waiting(
              clock(from),
              clock(to),
              held,
            ),
          }, style: tokens.text.row.copyWith(color: tokens.color.fg)),
          if (hold == DownloadHold.room)
            Wrap(
              spacing: ShioriSpace.s8,
              runSpacing: ShioriSpace.s8,
              children: [
                ShioriButton.secondary(
                  label: l10n.download_room_raise,
                  onPressed: () => pickDownloadRoom(context),
                ),
                if (read.isNotEmpty)
                  ShioriButton.secondary(
                    label:
                        '${l10n.delete_read_downloads} · '
                        '${downloadedSize(read, found)}',
                    maxLines: 3,
                    onPressed: () => deleteDownloadsAndMeasure(context, read),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
