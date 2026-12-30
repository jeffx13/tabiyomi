import 'dart:async';
import 'dart:io';

import 'package:mangayomi/modules/settings/downloads/pick_local_folder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/modules/settings/sync/storage_books.dart';
import 'package:mangayomi/services/sync/storage/book_files.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/title/chapter_bulk_actions.dart';
import 'package:mangayomi/modules/title/providers/export_metadata.dart';
import 'package:mangayomi/modules/library/widgets/category_selection_dialog.dart';
import 'package:mangayomi/modules/library/widgets/library_dialogs.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/discovery/title_match.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/share.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shiori/shiori.dart';

enum DetailAction {
  refresh(Symbols.refresh_rounded),
  setCategories(Symbols.label_rounded),
  share(Symbols.share_rounded),
  migrate(Symbols.swap_horiz_rounded),
  markAllRead(Symbols.done_all_rounded),
  extensionSettings(Symbols.extension_rounded),
  exportMetadata(Symbols.ios_share_rounded),
  markFinished(Symbols.task_alt_rounded),
  markNotFinished(Symbols.remove_done_rounded),
  keepOnDevice(Symbols.download_for_offline_rounded),
  deleteFiles(Symbols.delete_rounded);

  const DetailAction(this.icon);
  final IconData icon;

  String label(AppLocalizations l10n, ItemType itemType) => switch (this) {
    refresh => l10n.refresh,
    setCategories => l10n.set_categories,
    share => l10n.share,
    migrate => l10n.migrate,
    markAllRead =>
      itemType == ItemType.anime
          ? l10n.mark_all_as_seen
          : l10n.mark_all_as_read,
    extensionSettings => l10n.extension_settings,
    exportMetadata => l10n.export_metadata,
    markFinished => l10n.book_mark_finished,
    markNotFinished => l10n.book_mark_not_finished,
    keepOnDevice => l10n.keep_on_this_device,
    deleteFiles => l10n.delete_file_everywhere,
  };
}

void changeSourceOf(BuildContext context, Manga manga) =>
    manga.favorite ?? false
    ? context.push('/migrate', extra: manga)
    : context.push(
        '/globalSearch',
        extra: (withoutDub(manga.name ?? ''), manga.itemType),
      );

Future<void> openTitleWebsite(BuildContext context, Manga manga) async {
  final source = getSource(manga.lang!, manga.source!, manga.sourceId);
  final baseUrl = source?.baseUrl;
  if (source == null || baseUrl == null) {
    botToast(context.l10n.source_not_installed_named(manga.source ?? ''));
    return;
  }
  await context.push(
    '/mangawebview',
    extra: <String, dynamic>{
      'url': manga.link!.atSite(baseUrl),
      'sourceId': source.id.toString(),
      'title': manga.name!,
    },
  );
}

Future<void> handleDetailOverflowAction({
  required DetailAction value,
  required BuildContext context,
  required WidgetRef ref,
  required Manga manga,
  required bool isLocalArchive,
  required void Function(bool) checkForUpdate,
}) async {
  final l10n = l10nLocalizations(context)!;
  Source? installedSource() {
    final source = getSource(
      manga.lang!,
      manga.source!,
      manga.sourceId,
      installedOnly: true,
    );
    if (source == null) {
      botToast(l10n.source_not_installed_named(manga.source ?? ''));
    }
    return source;
  }

  switch (value) {
    case DetailAction.refresh:
      checkForUpdate(true);
      break;
    case DetailAction.setCategories:
      unawaited(
        showCategorySelectionDialog(
          context: context,
          ref: ref,
          itemType: manga.itemType,
          singleManga: manga,
        ),
      );
      break;
    case DetailAction.share:
      final source = installedSource();
      if (source == null) return;
      final box = context.findRenderObject() as RenderBox?;
      unawaited(
        shareOrCopy(
          ShareParams(
            text: manga.link!.atSite(source.baseUrl),
            sharePositionOrigin: box!.localToGlobal(Offset.zero) & box.size,
          ),
        ),
      );
      break;
    case DetailAction.migrate:
      changeSourceOf(context, manga);
      break;
    case DetailAction.extensionSettings:
      final source = installedSource();
      if (source == null) return;
      unawaited(context.push('/extension_detail', extra: source));
      break;
    case DetailAction.exportMetadata:
      try {
        final result = await pickFolderPath(context);
        if (result != null) {
          final headers = isLocalArchive
              ? null
              : ref.read(
                  headersProvider(
                    source: manga.source!,
                    lang: manga.lang!,
                    sourceId: manga.sourceId,
                  ),
                );
          await exportMangaMetadata(
            manga: manga,
            directory: Directory(result),
            headers: headers,
          );
          botToast(l10n.exported);
        }
      } catch (e) {
        botToast(l10n.failed_to_export_metadata(e));
      }
      break;
    case DetailAction.markFinished || DetailAction.markNotFinished:
      final read = value == DetailAction.markFinished;
      markWithUndo(
        ProviderScope.containerOf(context, listen: false),
        manga.chapters,
        read: read,
        said: (l10n) =>
            read ? l10n.book_marked_finished : l10n.book_marked_not_finished,
      );
      break;
    case DetailAction.markAllRead:
      markAllRead(context, manga);
      break;
    case DetailAction.deleteFiles:
      if (!await confirmDeleteLocalFiles(context, manga)) return;
      // Read before the title and chapters are deleted
      final kept = ref.read(bookFilesProvider).lying;
      final stored = [
        for (final book in BookFiles.libraryBooks().values)
          if (book.mangaId == manga.id && kept.containsKey(book.path))
            book.path,
      ];
      if (await deleteLocalTitle(manga) && context.mounted) {
        await offerStorageRemoval(context, ref, manga.name ?? '', stored);
        if (context.mounted) context.pop();
      }
      break;
    case DetailAction.keepOnDevice:
      // Apps can't pin a file in iCloud Drive, only Files can
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => ShioriDialog(
          title: l10n.keep_on_this_device,
          content: Text(l10n.keep_books_downloaded_tip),
          actions: [
            ShioriButton(
              label: l10n.ok,
              onPressed: () => Navigator.pop(dialogContext),
            ),
          ],
        ),
      );
      break;
  }
}

bool hasUnread(Manga manga) =>
    manga.chapters.any((chapter) => !(chapter.isRead ?? false));

void markAllRead(BuildContext context, Manga manga) => markWithUndo(
  ProviderScope.containerOf(context, listen: false),
  manga.chapters.where((chapter) => !(chapter.isRead ?? false)),
  read: true,
  said: (l10n) => manga.itemType.markedAs(l10n, read: true),
);
