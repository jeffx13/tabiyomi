import 'package:mangayomi/l10n/generated/app_localizations.dart';

String? startupErrorHint(AppLocalizations l10n, String error) {
  bool has(List<Object> any) =>
      any.any((e) => error.contains(e is int ? 'MdbxError ($e)' : '$e'));
  // OS errors: 11, 16, 35 on Apple and Linux, 32, 33 on Windows
  if (has([11, 16, 32, 33, 35])) return l10n.startup_in_use;
  if (has([28, 112, 'No space left'])) return l10n.startup_storage_full;
  // libmdbx fails like this on NFS volumes on macOS
  if (has([15, 'Block device required'])) return l10n.startup_shared_disk;
  if (has([13, 'Permission denied'])) return l10n.startup_not_allowed;
  return null;
}
