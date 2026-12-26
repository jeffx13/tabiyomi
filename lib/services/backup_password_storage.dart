import 'package:mangayomi/services/secure_storage.dart';
import 'package:mangayomi/repositories/backup_password_repository.dart';

class SecureStorageUnavailableException implements Exception {
  final Object cause;
  SecureStorageUnavailableException(this.cause);

  @override
  String toString() => 'SecureStorageUnavailableException: $cause';
}

class BackupPasswordStorage {
  BackupPasswordStorage._();

  static const _secureStorage = secureStorage;
  static const _key = 'backup_encryption_password';

  static Future<void> save(String password) async {
    try {
      await _secureStorage.write(key: _key, value: password);
      await _clearPlaintextFallback();
    } catch (e) {
      throw SecureStorageUnavailableException(e);
    }
  }

  static Future<void> savePlaintextFallback(String password) =>
      backupPasswordRepository.savePlaintextFallback(password);

  static Future<String?> get() async {
    try {
      final fromSecure = await _secureStorage.read(key: _key);
      if (fromSecure != null) return fromSecure;
    } catch (_) {}
    final fallback = await backupPasswordRepository.findPlaintextFallback();
    return fallback?.password;
  }

  static Future<void> clear() async {
    try {
      await _secureStorage.delete(key: _key);
    } catch (_) {}
    await _clearPlaintextFallback();
  }

  static Future<void> _clearPlaintextFallback() =>
      backupPasswordRepository.clearPlaintextFallback();
}
