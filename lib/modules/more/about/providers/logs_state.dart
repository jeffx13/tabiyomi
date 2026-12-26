import 'package:mangayomi/providers/settings_invalidation.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'logs_state.g.dart';

@riverpod
class LogsState extends _$LogsState {
  @override
  bool build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.enableLogs ?? false;
  }

  Future<void> set(bool value) {
    state = value;
    return settingsRepository.update((s) => s.enableLogs = value);
  }
}
