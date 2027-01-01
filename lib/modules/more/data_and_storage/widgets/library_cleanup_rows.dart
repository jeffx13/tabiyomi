import 'package:mangayomi/modules/more/data_and_storage/providers/pre_import_backup.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/storage_usage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/local_books/local_archive.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';

class LibraryCleanupRows extends ConsumerWidget {
  const LibraryCleanupRows({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ShioriSettingRow(
          icon: Symbols.cleaning_services_rounded,
          title: l10n.titles_outside_library,
          subtitle: l10n.titles_outside_library_subtitle,
          destructive: true,
          onTap: () => _wipe(
            context,
            ref,
            [
              for (final manga in mangaRepository.getNonFavorites())
                if (manga.source != 'local') manga,
            ],
            safetyCopy: true,
            hereOnly: true,
          ),
        ),
        ShioriSettingRow(
          icon: Symbols.folder_delete_rounded,
          title: l10n.local_titles,
          subtitle: l10n.local_titles_subtitle,
          destructive: true,
          onTap: () => _wipe(
            context,
            ref,
            [
              for (final manga in mangaRepository.getBySourceLocalOrArchive())
                if ((manga.favorite ?? false) || manga.isImported) manga,
            ],
            message: l10n.clear_local_library_msg,
            downloads: false,
            keepFolderRecords: true,
          ),
        ),
        ShioriSettingRow(
          icon: Symbols.delete_rounded,
          title: l10n.the_library,
          subtitle: l10n.the_library_subtitle,
          destructive: true,
          onTap: () => _clearLibrary(context, ref),
        ),
      ],
    );
  }
}

Future<void> _clearLibrary(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  final types = await showShioriMultiChoice<ItemType>(
    context,
    title: l10n.clear_library,
    confirmLabel: l10n.remove,
    options: [
      for (final type in ItemType.values)
        ShioriChoice(type, type.localized(l10n)),
    ],
  );
  if (types == null || types.isEmpty || !context.mounted) return;
  final mangas = mangaRepository.getByItemTypeNames(types);
  await _wipe(
    context,
    ref,
    mangas,
    safetyCopy: true,
    openedOnly: mangas.where((manga) => !(manga.favorite ?? false)).length,
  );
}

Future<void> _wipe(
  BuildContext context,
  WidgetRef ref,
  List<Manga> mangas, {
  String? message,
  bool safetyCopy = false,
  bool downloads = true,
  bool keepFolderRecords = false,
  bool hereOnly = false,
  int openedOnly = 0,
}) async {
  final l10n = context.l10n;
  if (mangas.isEmpty) {
    botToast(l10n.n_titles_removed(0));
    return;
  }
  final container = ProviderScope.containerOf(context, listen: false);
  final going = [
    for (final manga in mangas)
      if (!keepFolderRecords || manga.isImported) manga,
  ];
  final imported = (await keptCopies(going)).isNotEmpty;
  if (!context.mounted) return;
  var deleteFiles = !imported;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) => ShioriDialog(
        title: keepFolderRecords
            ? l10n.remove_from_library_confirm(mangas.length)
            : l10n.remove_titles_confirm(mangas.length - openedOnly),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: ShioriSpace.s8,
          children: [
            if (openedOnly > 0) Text(l10n.opened_titles_go_too(openedOnly)),
            if (message ?? (safetyCopy ? l10n.removed_titles_note : null)
                case final text?)
              Text(text),
            if (downloads || imported)
              ShioriSwitchRow(
                title: !downloads
                    ? l10n.also_delete_files
                    : imported
                    ? l10n.also_delete_imported_files
                    : l10n.also_delete_downloads,
                value: deleteFiles,
                onChanged: (v) => setState(() => deleteFiles = v),
              ),
          ],
        ),
        actions: [
          ShioriButton.quiet(
            label: l10n.cancel,
            onPressed: () => Navigator.pop(dialogContext, false),
          ),
          ShioriButton(
            label: l10n.remove,
            destructive: true,
            onPressed: () => Navigator.pop(dialogContext, true),
          ),
        ],
      ),
    ),
  );
  if (confirmed != true) return;
  if (safetyCopy) {
    try {
      await takeLibrarySafetyCopy(l10n.n_titles_removed(mangas.length));
    } catch (error, stack) {
      toastError(error, stack: stack, source: 'library_cleanup');
      return;
    }
    container.invalidate(lastLibrarySnapshotProvider);
  }
  if (downloads && deleteFiles) {
    for (final manga in mangas) {
      for (final chapter in chapterRepository.getAllByMangaId(manga.id)) {
        chapter.manga.value = manga;
        await chapter.deleteDownloadedFiles();
      }
    }
  }
  final copies = await keptCopies(deleteFiles ? going : const []);
  if (keepFolderRecords) {
    for (final manga in mangas) {
      await mangaRepository.removeFromLibrary(manga);
    }
  } else if (hereOnly) {
    await mangaRepository.forgetHere(mangas);
  } else {
    await mangaRepository.wipeMangas(mangas);
  }
  deleteKeptCopies(copies);
  container.invalidate(storageUsageProvider);
  botToast(l10n.n_titles_removed(mangas.length));
}
