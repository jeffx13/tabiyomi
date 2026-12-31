import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/modules/downloads/providers/queued_titles.dart';
import 'package:mangayomi/modules/downloads/widgets/download_actions.dart';
import 'package:mangayomi/modules/downloads/widgets/queue_words.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/download_manager/download_live.dart';
import 'package:mangayomi/services/download_manager/download_queue_order.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

const shownAtFirst = 5;

class DownloadsCover extends ConsumerWidget {
  const DownloadsCover(this.manga, {super.key});

  static const width = 44.0;

  final Manga manga;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ShioriThumbnail(
    width: width,
    height: width / coverAspect,
    child: RetriedCover(resolveCoverImage(manga, ref, line: true)),
  );
}

String _nameOf(
  BuildContext context,
  WidgetRef ref,
  Manga manga,
  QueuedChapter download,
) => chapterDisplayName(
  download.chapter,
  manga,
  context.l10n,
  byNumber: ref.watch(
    chapterNumberDisplayProvider.select((ids) => ids.contains(manga.id)),
  ),
).replaceAll(RegExp(r' (?=\d)'), '\u00a0');

class TitleStandLines extends ConsumerWidget {
  const TitleStandLines(this.title, {super.key, this.heading = false});

  final QueuedTitle title;

  final bool heading;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    listenable: queueChanges,
    builder: (context, _) {
      final l10n = context.l10n;
      final tokens = context.shiori;
      final style = tokens.caption.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      );
      final (:running, :held, share: _, :counts, :failed) = standOf(
        l10n,
        title,
      );
      final now = running == null
          ? held
          : [
              _nameOf(context, ref, title.manga, running),
              heading
                  ? percentOf(running.record)
                  : amountOf(l10n, running.record, title.manga.itemType),
            ].nonNulls.join(' · ');
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          if (now != null)
            Text(
              now,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: heading
                  ? tokens.text.row.copyWith(color: tokens.color.fg)
                  : style,
            ),
          Text.rich(
            TextSpan(
              text: counts,
              children: [
                if (failed != null) ...[
                  if (counts.isNotEmpty) const TextSpan(text: ' · '),
                  TextSpan(
                    text: failed,
                    style: TextStyle(color: tokens.color.error.foreground),
                  ),
                ],
              ],
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ],
      );
    },
  );
}

class QueuedTitleRow extends StatelessWidget {
  const QueuedTitleRow({
    super.key,
    required this.title,
    required this.open,
    required this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
  });

  final QueuedTitle title;
  final bool open;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    return Semantics(
      button: true,
      expanded: open,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTap: onSecondaryTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ShioriSpace.s16,
            vertical: ShioriSpace.s8,
          ),
          child: Row(
            spacing: ShioriSpace.s12,
            children: [
              DownloadsCover(title.manga),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: ShioriSpace.s4,
                  children: [
                    Text(
                      title.manga.name ?? '',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: tokens.text.row.copyWith(
                        color: tokens.color.fg,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    ListenableBuilder(
                      listenable: queueChanges,
                      builder: (context, _) => ShioriProgressBar(
                        value: standOf(context.l10n, title).share,
                        height: 4,
                      ),
                    ),
                    TitleStandLines(title),
                  ],
                ),
              ),
              Icon(
                open
                    ? Symbols.keyboard_arrow_up_rounded
                    : Symbols.keyboard_arrow_down_rounded,
                color: tokens.color.fgMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class QueuedTitleButtons extends ConsumerWidget {
  const QueuedTitleButtons(this.title, {super.key, this.onItsPage = false});

  final QueuedTitle title;

  final bool onItsPage;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    listenable: queueChanges,
    builder: (context, _) {
      final l10n = context.l10n;
      final actions = QueuedTitleActions(context, title);
      final failed = actions.failed.length;
      return Wrap(
        spacing: ShioriSpace.s8,
        runSpacing: ShioriSpace.s8,
        children: [
          if (failed > 0 && !onItsPage)
            ShioriButton.secondary(
              onCard: onItsPage,
              icon: Symbols.refresh_rounded,
              label: l10n.retry_n(failed),
              onPressed: actions.retry,
            ),
          if (actions.goes)
            ShioriButton.secondary(
              onCard: onItsPage,
              icon: Symbols.pause_rounded,
              label: l10n.pause,
              onPressed: actions.pause,
            )
          else if (actions.paused.isNotEmpty)
            ShioriButton.secondary(
              onCard: onItsPage,
              icon: Symbols.play_arrow_rounded,
              label: l10n.resume,
              onPressed: actions.resume,
            ),
          if (!onItsPage)
            ShioriButton.secondary(
              onCard: onItsPage,
              icon: Symbols.open_in_new_rounded,
              label: l10n.open_title,
              onPressed: actions.open,
            )
          else
            ShioriButton.secondary(
              onCard: onItsPage,
              icon: Symbols.close_rounded,
              label: l10n.cancel_all_downloads,
              onPressed: actions.cancel,
            ),
        ],
      );
    },
  );
}

class QueuedTitleActions {
  QueuedTitleActions(this.context, this.title)
    : _container = ProviderScope.containerOf(context, listen: false),
      _states = statesOf(title.downloads);

  final BuildContext context;
  final QueuedTitle title;

  final ProviderContainer _container;
  final Map<DownloadState, List<QueuedChapter>> _states;

  List<QueuedChapter> get failed => _states[DownloadState.failed] ?? const [];
  List<QueuedChapter> get paused => _states[DownloadState.paused] ?? const [];

  bool get goes =>
      _states.containsKey(DownloadState.running) ||
      _states.containsKey(DownloadState.waiting) ||
      _states.containsKey(DownloadState.tryingAgain);

  void retry() => unawaited(
    askAgain(_container, [for (final download in failed) download.chapter]),
  );

  void resume() => unawaited(
    askAgain(_container, [for (final download in paused) download.chapter]),
  );

  void pause() => unawaited(
    pauseDownloadsOf([
      for (final download in title.downloads)
        if (downloadStateOf(download.record) != DownloadState.failed)
          download.chapter,
    ]),
  );

  void open() =>
      unawaited(context.push('/manga-reader/detail', extra: title.manga.id));

  void cancel() => unawaited(
    cancelDownloads([for (final download in title.downloads) download.chapter]),
  );

  void move({required bool toTop}) => unawaited(
    _moveInQueue(_container, title.ids.toSet().contains, toTop: toTop),
  );

  void sortByChapter() {
    final queue = _container.read(queuedTitlesProvider) ?? const [];
    unawaited(
      DownloadQueueOrder.setOrder([
        for (final other in queue)
          ...other.manga.id == title.manga.id
              ? inChapterOrder(title)
              : other.ids,
      ]),
    );
  }

  void menu({bool opens = true}) {
    final l10n = context.l10n;
    showActions(context, title.manga.name ?? '', [
      if (failed.isNotEmpty)
        ShioriMenuItem(
          label: l10n.retry_n(failed.length),
          icon: Symbols.refresh_rounded,
          onSelected: retry,
        ),
      if (goes)
        ShioriMenuItem(
          label: l10n.pause,
          icon: Symbols.pause_rounded,
          onSelected: pause,
        )
      else if (paused.isNotEmpty)
        ShioriMenuItem(
          label: l10n.resume,
          icon: Symbols.play_arrow_rounded,
          onSelected: resume,
        ),
      if (opens)
        ShioriMenuItem(
          label: l10n.open_title,
          icon: Symbols.open_in_new_rounded,
          onSelected: open,
        ),
      ShioriMenuItem(
        label: l10n.move_series_to_top,
        icon: Symbols.vertical_align_top_rounded,
        onSelected: () => move(toTop: true),
      ),
      ShioriMenuItem(
        label: l10n.move_series_to_bottom,
        icon: Symbols.vertical_align_bottom_rounded,
        onSelected: () => move(toTop: false),
      ),
      if (!listEquals([...title.ids], inChapterOrder(title)))
        ShioriMenuItem(
          label: l10n.queue_in_chapter_order,
          icon: Symbols.format_list_numbered_rounded,
          onSelected: sortByChapter,
        ),
      ShioriMenuItem(
        label: l10n.cancel_all_for_this_series,
        icon: Symbols.close_rounded,
        destructive: true,
        onSelected: cancel,
      ),
    ]);
  }
}

Future<void> _moveInQueue(
  ProviderContainer container,
  bool Function(int id) moved, {
  required bool toTop,
}) => DownloadQueueOrder.setOrder(
  DownloadQueueOrder.move(
    [
      for (final title
          in container.read(queuedTitlesProvider) ?? const <QueuedTitle>[])
        ...title.ids,
    ],
    moved,
    toTop: toTop,
  ),
);

class QueuedChapterRow extends ConsumerWidget {
  const QueuedChapterRow({
    super.key,
    required this.manga,
    required this.download,
    this.start = ShioriSpace.s16,
    this.end = ShioriSpace.s16,
  });

  final Manga manga;
  final QueuedChapter download;

  final double start, end;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final (:record, :chapter) = download;
    final name = _nameOf(context, ref, manga, download);
    void menu() => _menu(context, name);
    return InkWell(
      onTap: menu,
      onLongPress: menu,
      onSecondaryTap: menu,
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: start,
          end: end - ShioriSpace.s12,
        ),
        child: ListenableBuilder(
          listenable: queueChanges,
          builder: (context, _) {
            final state = downloadStateOf(record);
            final failed = state == DownloadState.failed;
            return Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: ShioriSpace.s4,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: tokens.text.row.copyWith(
                            color: tokens.color.fg,
                          ),
                        ),
                        if (state == DownloadState.running)
                          ShioriProgressBar(
                            value: downloadShare(record),
                            height: 4,
                          ),
                        Text(
                          wordsOf(l10n, download, manga.itemType),
                          maxLines: failed ? 3 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: tokens.caption.copyWith(
                            color: failed
                                ? tokens.color.error.foreground
                                : null,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (failed || state == DownloadState.tryingAgain)
                  IconButton(
                    tooltip: l10n.retry,
                    icon: const Icon(Symbols.refresh_rounded),
                    onPressed: () => unawaited(
                      askForDownload(
                        ProviderScope.containerOf(context, listen: false),
                        chapter,
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: l10n.cancel,
                  icon: const Icon(Symbols.close_rounded),
                  color: tokens.color.fgMuted,
                  onPressed: () => unawaited(cancelDownloads([chapter])),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _menu(BuildContext context, String name) {
    final l10n = context.l10n;
    final container = ProviderScope.containerOf(context, listen: false);
    void move({required bool toTop}) => unawaited(
      _moveInQueue(container, (id) => id == download.record.id, toTop: toTop),
    );
    showActions(
      context,
      name,
      downloadActions(
        context,
        download.record,
        download.chapter,
        more: [
          ShioriMenuItem(
            label: l10n.move_to_top,
            icon: Symbols.vertical_align_top_rounded,
            onSelected: () => move(toTop: true),
          ),
          ShioriMenuItem(
            label: l10n.move_to_bottom,
            icon: Symbols.vertical_align_bottom_rounded,
            onSelected: () => move(toTop: false),
          ),
        ],
      ),
    );
  }
}
