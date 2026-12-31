library;

import 'package:flutter/foundation.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/modules/downloads/providers/queued_titles.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/download_manager/download_live.dart';
import 'package:mangayomi/services/download_manager/download_round.dart';
import 'package:mangayomi/utils/file_size.dart';

final queueChanges = Listenable.merge([
  downloadHeldChanges,
  runningDownloads,
  downloadLive,
  downloadsDone,
]);

String? percentOf(Download record) {
  final share = downloadShare(record);
  return share > 0 ? '${(share * 100).round()}%' : null;
}

String amountOf(AppLocalizations l10n, Download record, ItemType kind) {
  final live = downloadLive.value[record.id];
  final bytes = live?.bytes, totalBytes = live?.totalBytes, speed = live?.speed;
  final said = [
    if (live != null && kind == ItemType.manga && live.total > 0)
      l10n.page_of(live.done, live.total)
    else if (bytes != null && totalBytes != null)
      l10n.done_of_total(
        bytes.formattedFileSize(),
        totalBytes.formattedFileSize(),
      )
    else
      ?percentOf(record),
    if (speed != null) l10n.per_second(speed.round().formattedFileSize()),
  ].join(' · ');
  return said.isEmpty ? l10n.background_downloading : said;
}

String wordsOf(AppLocalizations l10n, QueuedChapter download, ItemType kind) {
  final (:record, :chapter) = download;
  return downloadHeldBy(l10n, record, chapter) ??
      (downloadStateOf(record) == DownloadState.running
          ? amountOf(l10n, record, kind)
          : l10n.waiting);
}

String stateInWords(AppLocalizations l10n, Download record, Chapter chapter) {
  final held = downloadHeldBy(l10n, record, chapter);
  return switch (downloadStateOf(record)) {
    DownloadState.running => [
      l10n.background_downloading,
      ?percentOf(record),
    ].join(' · '),
    DownloadState.failed when record.error != null =>
      '${l10n.download_failed} · $held',
    _ => held ?? l10n.waiting,
  };
}

typedef TitleStand = ({
  QueuedChapter? running,

  String? held,

  double share,

  String counts,
  String? failed,
});

TitleStand standOf(AppLocalizations l10n, QueuedTitle title) {
  final states = statesOf(title.downloads);
  int count(DownloadState state) => states[state]?.length ?? 0;
  final running = states[DownloadState.running]?.first;
  final held = [
    ...?states[DownloadState.waiting],
    ...?states[DownloadState.tryingAgain],
    ...?states[DownloadState.paused],
  ].firstOrNull;
  final done = downloadsDone.value[title.manga.id] ?? 0;
  final total = done + title.downloads.length;
  final waiting =
      count(DownloadState.waiting) + count(DownloadState.tryingAgain);
  final failed = count(DownloadState.failed);
  return (
    running: running,
    held: running != null || held == null
        ? null
        : downloadHeldBy(l10n, held.record, held.chapter),
    share:
        [
          done.toDouble(),
          for (final download in title.downloads)
            downloadShare(download.record),
        ].reduce((a, b) => a + b) /
        total,
    counts: [
      if (done > 0) l10n.n_of_m_done(done, total),
      if (waiting > 0) l10n.n_waiting(waiting),
      if (count(DownloadState.paused) case final paused when paused > 0)
        l10n.n_paused(paused),
    ].join(' · '),
    failed: failed == 0 ? null : l10n.n_failed(failed),
  );
}
