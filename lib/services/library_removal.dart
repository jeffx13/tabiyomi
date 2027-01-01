import 'package:mangayomi/l10n/generated/app_localizations.dart';

import 'dart:async';

import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/downloads_by_title.dart';
import 'package:mangayomi/services/local_books/local_archive.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:shiori/shiori.dart';

Future<void> removeTitles(
  List<Manga> titles, {
  bool fromLibrary = true,
  List<Chapter> downloads = const [],
  bool files = false,
  void Function()? restored,
}) async {
  if (titles.isEmpty) return;
  final ids = [for (final title in titles) title.id!];
  final imports = [
    if (fromLibrary)
      for (final title in titles)
        if (title.isImported) title.id!,
  ];
  final removedAt = fromLibrary
      ? await mangaRepository.setInLibrary(ids, false)
      : null;

  final removal = await DownloadRemoval.begin(downloads);

  String said(AppLocalizations l10n) => switch (ids.length) {
    _ when !fromLibrary => l10n.n_downloads_deleted(downloads.length),
    _ when files && imports.isNotEmpty => l10n.removed_with_imported_files,
    1 => l10n.removed_from_library,
    final count => l10n.titles_removed(count),
  };
  void putBack() {
    unawaited(removal.undo().then((_) => restored?.call()));
    if (fromLibrary) unawaited(mangaRepository.setInLibrary(ids, true));
  }

  if (imports.isEmpty && removal.count == 0) {
    botToast(
      localizedMessage(said),
      tone: ShioriToastTone.success,
      actions: [
        if (fromLibrary)
          ShioriToastAction(localizedMessage((l10n) => l10n.undo), putBack),
      ],
    );
    return;
  }
  toastWithUndo(
    localizedMessage(said),
    act: () {
      unawaited(removal.commit());
      unawaited(_forget(imports, removedAt, files: files));
    },
    undo: putBack,
  );
}

Future<void> deleteDownloadsWithUndo(
  List<Chapter> chapters, {
  void Function()? settled,
}) async {
  if (chapters.isEmpty) return;
  final removal = await DownloadRemoval.begin(chapters);
  void end(Future<void> done) => unawaited(done.then((_) => settled?.call()));
  toastWithUndo(
    localizedMessage((l10n) => l10n.n_downloads_deleted(removal.count)),
    act: () => end(removal.commit()),
    undo: () => end(removal.undo()),
  );
}

Future<void> _forget(
  List<int> imports,
  int? removedAt, {
  required bool files,
}) async {
  for (final id in imports) {
    final title = mangaRepository.findById(id);
    if (title == null ||
        title.favorite == true ||
        title.updatedAt != removedAt) {
      continue;
    }
    if (files && !deleteKeptCopies(await keptCopies([title]))) continue;
    await mangaRepository.wipeMangas([title]);
  }
}
