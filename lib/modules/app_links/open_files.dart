import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_format.dart';
import 'package:mangayomi/modules/more/data_and_storage/widgets/unified_restore.dart';
import 'package:mangayomi/modules/onboarding/providers/onboarding_state_provider.dart';
import 'package:mangayomi/providers/incognito_mode_state_provider.dart';
import 'package:mangayomi/providers/security_state_provider.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/services/local_books/local_archive.dart';
import 'package:mangayomi/services/local_books/local_file_classifier.dart';
import 'package:mangayomi/services/local_books/opened_files.dart';
import 'package:mangayomi/services/opened_videos.dart';
import 'package:mangayomi/services/reader/next_chapter.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/riverpod.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:path/path.dart' as p;

Future<void> pickAndOpenFiles(
  BuildContext context,
  WidgetRef ref, {
  bool videosOnly = false,
  bool videos = true,
  bool replacing = false,
}) async {
  final extensions = [
    if (!videosOnly) ...[
      ...archiveExtensions,
      ...bookExtensions,
      ...audioExtensions,
      ...backupExtensions,
      // Android has no type for backup files, so allow bin too
      if (isAndroid) 'bin',
    ],
    if (videos) ...videoExtensions,
  ];
  final List<OpenedFile> files;
  if (isIOS || isAndroid && videosOnly) {
    files = await OpenedFiles.pick(extensions, inPlace: videoExtensions);
  } else {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: extensions,
      linuxOptions: const LinuxOptions(lockParentWindow: true),
    );
    files = [
      for (final file in picked)
        (name: file.name, path: file.path, error: null, size: null),
    ];
  }
  if (files.isEmpty || !context.mounted) return;
  await openFiles(ref, files, dialogContext: context, replacing: replacing);
}

List<OpenedFile> filesAmong(List<String> arguments) => [
  for (final argument in arguments)
    if (argument.startsWith('file:')
            ? Uri.parse(argument).toFilePath()
            : argument
        case final path
        when File(path).existsSync() &&
            (isVideoFile(path) || isBackupFile(path)))
      (
        name: p.basename(path),
        path: File(path).absolute.path,
        error: null,
        size: null,
      ),
];

Future<void> _playVideos(
  List<OpenedFile> videos, {
  required bool replacing,
}) async {
  final chapter = await keepOpenedVideos([
    for (final file in videos)
      (
        name: file.name,
        path: file.path!,
        size: file.size ?? await File(file.path!).length(),
      ),
  ]);
  final context = navigatorKey.currentContext;
  if (context == null || !context.mounted) return;
  await (replacing ? pushReplacementMangaReaderView : pushMangaReaderView)(
    context: context,
    chapter: chapter,
  );
}

final openedBackupProvider = StateProvider<String?>(() => null);

Future<void> _restoring = Future.value();

Future<void> restoreOpenedBackups(
  WidgetRef ref,
  List<String> paths, {
  VoidCallback? beforeRestore,
}) {
  final container = ProviderScope.containerOf(ref.context, listen: false);
  return _restoring = _restoring.then((_) async {
    for (final path in paths) {
      await _unlocked(container);
      if (!container.read(onboardingCompletedStateProvider)) {
        container.read(openedBackupProvider.notifier).state = path;
        continue;
      }
      beforeRestore?.call();
      final context = navigatorKey.currentContext;
      if (context == null || !context.mounted) return;
      await restoreBackupFile(context, ref, path);
      await discardHandover(path);
    }
  });
}

Future<void> _unlocked(ProviderContainer container) async {
  if (!container.read(appLockedProvider)) return;
  final unlocked = Completer<void>();
  final lock = container.listen(appLockedProvider, (_, locked) {
    if (!locked && !unlocked.isCompleted) unlocked.complete();
  });
  await unlocked.future;
  lock.close();
}

Future<void> openFiles(
  WidgetRef ref,
  List<OpenedFile> files, {
  BuildContext? dialogContext,
  VoidCallback? beforeRestore,
  bool replacing = false,
}) async {
  final container = ProviderScope.containerOf(ref.context, listen: false);
  // Toasts need a first frame, files can arrive before it on cold start
  await WidgetsBinding.instance.endOfFrame;
  final failures = <(Object, StackTrace?)>[];
  final messages = <String>[];
  void failed(String name, String reason, Object error, [StackTrace? s]) {
    failures.add((error, s));
    messages.add(
      localizedMessage((l10n) => l10n.book_open_failed(name, reason)),
    );
  }

  final paths = <String>[];
  final videos = <OpenedFile>[];
  final backups = <String>[];
  for (final file in files) {
    final path = file.path;
    if (path == null) {
      failed(file.name, file.error ?? '', '${file.name}: ${file.error}');
    } else if (path.startsWith('content:') || isVideoFile(file.name)) {
      videos.add(file);
    } else if (isBackupFile(path)) {
      backups.add(path);
    } else {
      paths.add(path);
    }
  }
  if (backups.isNotEmpty) {
    await restoreOpenedBackups(ref, backups, beforeRestore: beforeRestore);
    if (paths.isEmpty && videos.isEmpty && failures.isEmpty) return;
  }
  ImportResult? result;
  void Function() hideAdding = () {};
  if (paths.isNotEmpty) {
    hideAdding = botToast(
      localizedMessage(
        (l10n) => l10n.adding_book(paths.map(p.basename).join(', ')),
      ),
    );
    try {
      final series = await askVolumes(
        paths,
        context: dialogContext?.mounted == true ? dialogContext : null,
      );
      result = await container.read(
        openedFilesProvider(paths, series: series).future,
      );
    } catch (e, stack) {
      failed(
        files.map((f) => f.name).join(', '),
        errorToastMessage(e),
        e,
        stack,
      );
    }
  }
  final manga = result?.titles.firstOrNull;
  final told = result?.message != null;
  if (failures.isEmpty) {
    hideAdding();
    if (result != null) reportImport(result);
  } else {
    for (final (error, stack) in failures.skip(1)) {
      recordError(error, stack: stack, source: 'open in');
    }
    final (error, stack) = failures.first;
    toastError(
      error,
      stack: stack,
      source: 'open in',
      message: messages.join('\n'),
    );
  }
  if (videos.isNotEmpty) {
    try {
      await _playVideos(videos, replacing: replacing);
    } catch (e, stack) {
      toastError(e, stack: stack, source: 'open in');
    }
    return;
  }
  if (manga == null) return;
  if (!await openImported(container, manga) && failures.isEmpty && !told) {
    botToast(localizedMessage((l10n) => l10n.added_to_library));
  }
}

Future<bool> openImported(ProviderContainer container, Manga manga) async {
  final context = navigatorKey.currentContext;
  if (context == null || !context.mounted) return false;
  final chapter =
      resumeTargetFor(
        manga,
        incognito: container.read(incognitoModeStateProvider),
      ) ??
      manga.getChapterListForReading().firstOrNull;
  if (chapter == null) return false;
  chapter.manga.value ??= manga;
  await pushMangaReaderView(context: context, chapter: chapter);
  return true;
}
