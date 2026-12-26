import 'package:mangayomi/repositories/settings_repository.dart';

class CfProxyStore {
  static String get url => settingsRepository.current.cfProxyUrl ?? '';

  static void setUrl(String value) {
    settingsRepository.update((s) => s.cfProxyUrl = value);
  }
}
