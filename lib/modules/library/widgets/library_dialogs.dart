import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/app_links/open_files.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/modules/library/providers/library_state_provider.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_format.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/downloads_by_title.dart';
import 'package:mangayomi/services/library_removal.dart';
import 'package:mangayomi/services/local_books/local_archive.dart';
import 'package:mangayomi/services/local_books/local_directory_access.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/services/local_books/open_rules.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shiori/shiori.dart';

typedef _Removal = ({bool fromLibrary, bool downloads, bool files});

Future<_Removal?> _askRemoval(
  BuildContext context,
  List<Manga> titles, {
  bool withDownloads = false,
}) async {
  final withFiles = (await keptCopies([
    for (final title in titles)
      if (title.isImported) title,
  ])).isNotEmpty;
  var wish = (fromLibrary: true, downloads: false, files: false);
  if (!withDownloads && !withFiles) return wish;
  if (!context.mounted) return null;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      final l10n = context.l10n;
      return StatefulBuilder(
        builder: (context, setState) {
          void now({bool? fromLibrary, bool? downloads, bool? files}) =>
              setState(
                () => wish = (
                  fromLibrary: fromLibrary ?? wish.fromLibrary,
                  downloads: downloads ?? wish.downloads,
                  files: files ?? wish.files,
                ),
              );
          return ShioriDialog(
            title: l10n.remove_n_titles(titles.length),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (withDownloads) ...[
                  ShioriSwitchRow(
                    title: l10n.from_library,
                    value: wish.fromLibrary,
                    onChanged: (v) => now(fromLibrary: v),
                  ),
                  ShioriSwitchRow(
                    title: titles.first.itemType == ItemType.anime
                        ? l10n.downloaded_episodes
                        : l10n.downloaded_chapters,
                    value: wish.downloads,
                    onChanged: (v) => now(downloads: v),
                  ),
                ],
                if (withFiles)
                  ShioriSwitchRow(
                    title: l10n.also_delete_files,
                    value: wish.files,
                    onChanged: wish.fromLibrary ? (v) => now(files: v) : null,
                  ),
              ],
            ),
            actions: [
              ShioriButton.quiet(
                label: l10n.cancel,
                onPressed: () => Navigator.pop(context, false),
              ),
              ShioriButton(
                label: l10n.remove,
                destructive: true,
                onPressed: wish.fromLibrary || wish.downloads
                    ? () => Navigator.pop(context, true)
                    : null,
              ),
            ],
          );
        },
      );
    },
  );
  return confirmed == true ? wish : null;
}

Future<bool> removeTitle(BuildContext context, Manga title) async {
  final wish = await _askRemoval(context, [title]);
  if (wish == null) return false;
  await removeTitles([title], files: wish.files);
  return true;
}

Future<void> removeMarkedTitles(BuildContext context, WidgetRef ref) async {
  final titles = [
    for (final id in ref.read(mangasListStateProvider))
      ?mangaRepository.findById(id),
  ];
  final downloads = downloadsOf({for (final title in titles) title.id!});
  final wish = await _askRemoval(
    context,
    titles,
    withDownloads: downloads.isNotEmpty,
  );
  if (wish == null || !context.mounted) return;
  final container = ProviderScope.containerOf(context, listen: false);
  ref.read(mangasListStateProvider.notifier).clear();
  ref.read(isLongPressedStateProvider.notifier).update(false);
  await removeTitles(
    titles,
    fromLibrary: wish.fromLibrary,
    downloads: wish.downloads ? downloads : const [],
    files: wish.files,
    restored: () => restartQueue(container),
  );
}

/// Never delete a local folder itself or a shared one like Downloads
Future<({String dir, List<String> failed})> _deleteFiles(Manga manga) async {
  final own = await resolveLocalArchivePath(manga.link ?? '');
  final failed = <String>[];
  final listed = <String>{};
  for (var chapter in manga.chapters) {
    final path = chapter.archivePath;
    if (path == null || path.isEmpty) continue;
    final resolvedPath = await resolveLocalArchivePath(path);
    final dir = p.dirname(resolvedPath);
    // A file in an unreachable folder only looks deleted
    if (await localFolderProblem(path) != null) {
      failed.add(resolvedPath);
      continue;
    }
    try {
      // On iOS, listing the folder also grants access to it
      if (listed.add(dir)) await LocalDirectoryAccess.listDirectory(dir);
      if (FileSystemEntity.isDirectorySync(resolvedPath)) {
        if (p.isWithin(own, resolvedPath)) {
          Directory(resolvedPath).deleteSync(recursive: true);
        }
        continue;
      }
      final file = File(resolvedPath);
      if (file.existsSync()) file.deleteSync();
      final stub = File(p.join(dir, '.${p.basename(resolvedPath)}.icloud'));
      if (stub.existsSync()) stub.deleteSync();
    } catch (_) {
      failed.add(resolvedPath);
    }
  }
  final dir = FileSystemEntity.isDirectorySync(own) ? own : '';
  return (dir: dir, failed: failed);
}

Future<bool> confirmDeleteLocalFiles(BuildContext context, Manga manga) {
  final l10n = l10nLocalizations(context)!;
  final files = summarizeNames([
    for (final chapter in manga.chapters)
      if ((chapter.archivePath ?? '').isNotEmpty)
        p.basename(chapter.archivePath!),
  ]);
  return showShioriConfirm(
    context,
    title: manga.name ?? '',
    message: l10n.delete_local_files_msg(files),
    confirmLabel: l10n.delete_file_everywhere,
    cancelLabel: l10n.cancel,
    destructive: true,
  );
}

Future<bool> deleteLocalTitle(Manga manga) async {
  final (:dir, :failed) = await _deleteFiles(manga);
  if (failed.isNotEmpty) {
    botToast(
      localizedMessage(
        (l10n) => l10n.local_files_not_deleted(manga.name ?? ''),
      ),
      tone: ShioriToastTone.error,
      second: 6,
      maxLines: 3,
    );
    return false;
  }
  try {
    final folder = Directory(dir);
    if (dir.isNotEmpty && folder.existsSync() && folder.listSync().isEmpty) {
      folder.deleteSync();
    }
  } catch (_) {}
  await mangaRepository.wipeMangas([manga]);
  return true;
}

Future<void> showImportLocalDialog(
  BuildContext context,
  WidgetRef ref,
  ItemType itemType,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  void Function() hideAdding = () {};
  try {
    final picked = await pickImportFiles(itemType, backups: true);
    final backups = [
      for (final file in picked)
        if (file.path case final path? when isBackupFile(path)) path,
    ];
    if (backups.isNotEmpty) await restoreOpenedBackups(ref, backups);
    final files = [
      for (final file in picked)
        if (!backups.contains(file.path)) file,
    ];
    if (files.isEmpty) return;
    hideAdding = botToast(
      localizedMessage(
        (l10n) => l10n.adding_book(files.map((f) => f.name).join(', ')),
      ),
      second: 3600,
    );
    final result = await container.read(
      importArchivesFromFileProvider(
        null,
        itemType: itemType,
        picked: files,
      ).future,
    );
    hideAdding();
    final titles = result.titles;
    Future<void> open() => openImported(container, titles.single);
    if (titles.length == 1 && itemType == ItemType.novel) {
      reportImport(result);
      await open();
    } else if (titles.length == 1) {
      botToast(
        result.message ?? localizedMessage((l10n) => l10n.added_to_library),
        tone: result.failed ? ShioriToastTone.error : ShioriToastTone.info,
        actions: [
          ShioriToastAction(localizedMessage((l10n) => l10n.open), open),
        ],
      );
    } else if (result.message == null && titles.isNotEmpty) {
      botToast(localizedMessage((l10n) => l10n.books_added(titles.length)));
    } else {
      reportImport(result);
    }
  } catch (e, stack) {
    hideAdding();
    toastError(e, stack: stack, source: 'import');
  }
}
