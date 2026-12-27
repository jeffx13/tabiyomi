import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/services/local_books/open_rules.dart';
import 'package:mangayomi/utils/extensions/others.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:path/path.dart' as p;

class LocalFileUnavailable implements Exception {
  const LocalFileUnavailable(this.problem, this.folder);
  final LocalFileProblem problem;
  final String folder;

  @override
  String toString() =>
      localizedMessage((l) => localFileProblemMessage(l, problem, folder));
}

(String, String) localFileProblemWords(
  AppLocalizations l10n,
  LocalFileProblem problem,
  String folder,
) => switch (problem) {
  LocalFileProblem.folderNotSetUp => (
    l10n.not_on_this_device,
    l10n.folder_not_set_up_advice(folder),
  ),
  LocalFileProblem.elsewhere => (
    l10n.not_on_this_device,
    l10n.files_elsewhere_advice,
  ),
  _ => (l10n.cannot_open_title, localFileProblemMessage(l10n, problem, folder)),
};

String comingFileText(AppLocalizations l10n, String path, int? size) =>
    size == null
    ? l10n.book_downloading_name(p.basename(path))
    : l10n.book_downloading(p.basename(path), size.formattedFileSize());

String localFileProblemMessage(
  AppLocalizations l10n,
  LocalFileProblem problem,
  String folder,
) => switch (problem) {
  LocalFileProblem.folderNotSetUp => l10n.book_folder_not_set_up(folder),
  LocalFileProblem.folderUnreachable => l10n.local_folder_unreachable(folder),
  LocalFileProblem.missing => l10n.book_file_missing(folder),
  LocalFileProblem.elsewhere =>
    '${l10n.not_on_this_device}\n${l10n.files_elsewhere_advice}',
  LocalFileProblem.notDownloaded => l10n.file_not_downloaded,
  LocalFileProblem.stillDownloading => l10n.book_still_downloading,
};
