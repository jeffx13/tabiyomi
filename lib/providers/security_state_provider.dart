import 'package:mangayomi/providers/incognito_mode_state_provider.dart';
import 'package:mangayomi/providers/settings_invalidation.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/secure_screen.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'security_state_provider.g.dart';

@riverpod
class AppLockEnabledState extends _$AppLockEnabledState {
  @override
  bool build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.appLockEnabled ?? false;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.appLockEnabled = value);
  }
}

/// keepAlive, or turning the lock on rebuilds it as locked
@Riverpod(keepAlive: true)
class AppUnlockedState extends _$AppUnlockedState {
  // Don't watch settings, a sync would lock the app while in use
  @override
  bool build() {
    final lockEnabled = settingsRepository.current.appLockEnabled ?? false;
    return !lockEnabled;
  }

  void unlock() => state = true;

  void lock() => state = false;
}

@riverpod
bool appLocked(Ref ref) =>
    !isLinux &&
    ref.watch(appLockEnabledStateProvider) &&
    !ref.watch(appUnlockedStateProvider);

@riverpod
class AppLockDelayState extends _$AppLockDelayState {
  @override
  int build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.appLockDelayMinutes ?? 0;
  }

  void set(int value) {
    state = value;
    settingsRepository.update((s) => s.appLockDelayMinutes = value);
  }
}

@riverpod
class SecureScreenState extends _$SecureScreenState {
  @override
  SecureScreenMode build() {
    ref.watch(settingsRowProvider);
    final index = settingsRepository.current.secureScreen ?? 0;
    return SecureScreenMode.values[index.clamp(
      0,
      SecureScreenMode.values.length - 1,
    )];
  }

  void set(SecureScreenMode value) {
    state = value;
    settingsRepository.update((s) => s.secureScreen = value.index);
  }
}

@riverpod
bool secureScreenOn(Ref ref) => isScreenSecure(
  ref.watch(secureScreenStateProvider),
  incognito: ref.watch(incognitoModeStateProvider),
);

@riverpod
class HideNotificationContentState extends _$HideNotificationContentState {
  @override
  bool build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.hideNotificationContent ?? false;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.hideNotificationContent = value);
  }
}
