import 'package:flutter/foundation.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'onboarding_state_provider.g.dart';

@riverpod
class OnboardingCompletedState extends _$OnboardingCompletedState {
  // Don't watch settings, synced repos would close onboarding
  @override
  bool build() {
    final settings = settingsRepository.current;
    final completed = settings.onboardingCompleted;
    if (completed != null) return completed;
    if (kDebugMode) return true;
    return (settings.mangaExtensionsRepo?.isNotEmpty ?? false) ||
        (settings.animeExtensionsRepo?.isNotEmpty ?? false) ||
        (settings.novelExtensionsRepo?.isNotEmpty ?? false);
  }

  void complete() => _set(true);

  /// False, not null: null counts as done if there is a repository
  void showAgain() => _set(false);

  void _set(bool value) {
    state = value;
    settingsRepository.update((s) => s.onboardingCompleted = value);
  }
}
