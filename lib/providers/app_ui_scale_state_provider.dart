import 'package:mangayomi/providers/settings_invalidation.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'app_ui_scale_state_provider.g.dart';

@riverpod
class AppUiScaleState extends _$AppUiScaleState {
  @override
  double build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.appUiScale ?? 1.0;
  }

  void set(double value, {bool end = false}) {
    state = value;
    if (end) {
      settingsRepository.update((s) => s.appUiScale = state);
    }
  }
}
