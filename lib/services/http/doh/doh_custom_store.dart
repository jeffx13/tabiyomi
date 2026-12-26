import 'package:mangayomi/repositories/settings_repository.dart';

class DohCustomStore {
  static String get url => settingsRepository.current.customDohUrl ?? '';

  static void setUrl(String value) {
    settingsRepository.update((s) => s.customDohUrl = value);
  }
}
