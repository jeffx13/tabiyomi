import 'package:isar_community/isar.dart';
part 'backup_password_fallback.g.dart';

/// Unencrypted, keep it out of Settings since that syncs
@collection
@Name("BackupPasswordFallback")
class BackupPasswordFallback {
  Id id = 0;

  String? password;
}
