import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/library_removal.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/modules/downloads/widgets/download_actions.dart';
import 'package:mangayomi/modules/downloads/widgets/queue_words.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/download_manager/download_live.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/services/web_chapter_files.dart';
import 'package:mangayomi/utils/share.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:mangayomi/providers/chapter_downloads_provider.dart';

const chapterDownloadTarget = 44.0;
const _targetConstraints = BoxConstraints.tightFor(
  width: chapterDownloadTarget,
  height: chapterDownloadTarget,
);

bool showsDownload(WidgetRef ref, Chapter chapter, {required bool canFetch}) =>
    canFetch ||
    ref.watch(
      downloadedChapterIdsProvider.select(
        (ids) => ids.value?.contains(chapter.id) ?? false,
      ),
    ) ||
    ref.watch(
      pendingDownloadsProvider.select(
        (records) => records.value?.containsKey(chapter.id) ?? false,
      ),
    );

class ChapterPageDownload extends ConsumerWidget {
  static final _finished = Download(
    succeeded: 0,
    failed: 0,
    total: 0,
    isDownload: true,
    isStartDownload: false,
  );

  final Chapter chapter;

  const ChapterPageDownload({super.key, required this.chapter});

  Future<List<XFile>> _filesToSend() async {
    if (chapter.manga.value?.itemType == ItemType.novel) {
      final directory = await downloadedTextDirectory(chapter);
      final page = directory == null
          ? null
          : await exportDownloadedChapter(
              directory,
              await getTemporaryDirectory(),
            );
      if (page != null) return [XFile(page.path)];
    }
    return (await _downloadedFiles()).map((e) => XFile(e.path)).toList();
  }

  void _sendFile(BuildContext context) async {
    final files = await _filesToSend();
    if (files.isNotEmpty && context.mounted) {
      final box = context.mounted
          ? context.findRenderObject() as RenderBox?
          : null;
      final origin = box != null && box.hasSize
          ? (box.localToGlobal(Offset.zero) & box.size)
          : null;
      unawaited(
        shareOrCopy(
          ShareParams(
            files: files,
            text: chapter.name,
            sharePositionOrigin: origin,
          ),
        ),
      );
    }
  }

  Future<List<File>> _downloadedFiles() async {
    final files = <File>[];
    for (final entity in await chapter.downloadedFilesOnDisk()) {
      if (entity is File && await entity.exists()) {
        files.add(entity);
      } else if (entity is Directory && await entity.exists()) {
        await for (final child in entity.list()) {
          if (child is File) {
            files.add(child);
          }
        }
      }
    }
    return files;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = l10nLocalizations(context)!;
    final downloaded = ref.watch(
      downloadedChapterIdsProvider.select(
        (ids) => ids.asData?.value.contains(chapter.id),
      ),
    );
    final pendingReady = ref.watch(
      pendingDownloadsProvider.select((map) => map.hasValue),
    );
    final pending = ref.watch(
      pendingDownloadsProvider.select((map) => map.asData?.value[chapter.id]),
    );
    // Without this fallback, downloaded rows flash as not downloaded
    final Download? download = downloaded == null || !pendingReady
        ? downloadRepository.getByChapterId(chapter.id)
        : downloaded
        ? _finished
        : pending;
    return SizedBox.square(
      dimension: chapterDownloadTarget,
      child: switch (download) {
        null => IconButton(
          tooltip: l10n.download,
          constraints: _targetConstraints,
          icon: const Icon(Symbols.arrow_downward_rounded),
          color: context.shiori.color.fgMuted,
          onPressed: () => unawaited(
            askForDownload(ProviderScope.containerOf(context), chapter),
          ),
        ),
        Download(isDownload: true) => _statusMenu(
          tooltip: l10n.downloaded,
          icon: Icon(
            Symbols.check_circle_rounded,
            fill: 1,
            color: context.shiori.color.fgMuted,
          ),
          items: [
            ShioriMenuItem(
              label: l10n.send,
              icon: Symbols.send_rounded,
              onSelected: () => _sendFile(context),
            ),
            ShioriMenuItem(
              label: l10n.delete,
              icon: Symbols.delete_rounded,
              destructive: true,
              onSelected: () => deleteDownloadsWithUndo([chapter]),
            ),
          ],
        ),
        _ => ListenableBuilder(
          listenable: queueChanges,
          builder: (context, _) => _statusMenu(
            tooltip: stateInWords(l10n, download, chapter),
            icon: DownloadStateIcon(download),
            items: downloadActions(context, download, chapter),
          ),
        ),
      },
    );
  }
}

class DownloadStateIcon extends StatelessWidget {
  const DownloadStateIcon(this.record, {super.key});

  final Download record;

  @override
  Widget build(BuildContext context) {
    final color = context.shiori.color;
    return switch (downloadStateOf(record)) {
      DownloadState.running => _ring(color),
      DownloadState.failed => Icon(
        Symbols.error_rounded,
        color: color.error.foreground,
      ),
      DownloadState.paused => Icon(
        Symbols.pause_circle_rounded,
        color: color.fgMuted,
      ),
      DownloadState.waiting when downloadWait.value == DownloadWait.wifi =>
        Icon(Symbols.wifi_off_rounded, color: color.fgMuted),
      _ => Icon(Symbols.schedule_rounded, color: color.fgMuted),
    };
  }

  Widget _ring(ShioriColors color) {
    final share = downloadShare(record);
    return SizedBox.square(
      dimension: 20,
      child: CircularProgressIndicator(
        value: share > 0 ? share : null,
        strokeWidth: 3,
        color: color.accent,
        backgroundColor: color.ink3,
      ),
    );
  }
}

Widget _statusMenu({
  required String tooltip,
  required Widget icon,
  required List<ShioriMenuItem> items,
}) => ShioriMenuAnchor(
  menuChildren: [for (final item in items) ShioriMenuEntry(item)],
  builder: (context, controller, _) => IconButton(
    tooltip: tooltip,
    padding: EdgeInsets.zero,
    constraints: _targetConstraints,
    onPressed: () => controller.isOpen ? controller.close() : controller.open(),
    icon: icon,
  ),
);
