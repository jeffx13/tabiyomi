import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/providers/settings_invalidation.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/platform_utils.dart';

final animeOnlyTvModeProvider = NotifierProvider<AnimeOnlyTvMode, bool>(
  AnimeOnlyTvMode.new,
);

class AnimeOnlyTvMode extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.tvAnimeOnlyOverride ?? isTv;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.tvAnimeOnlyOverride = value);
  }
}

final tvPlayerStyleProvider = NotifierProvider<TvPlayerStyle, bool>(
  TvPlayerStyle.new,
);

class TvPlayerStyle extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.tvPlayerStyle ?? true;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.tvPlayerStyle = value);
  }
}

final tvHomeStyleProvider = NotifierProvider<TvHomeStyle, bool>(
  TvHomeStyle.new,
);

class TvHomeStyle extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.tvHomeStyle ?? isTv;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.tvHomeStyle = value);
  }
}

final tvHomeGenreRowsProvider = NotifierProvider<TvHomeGenreRows, bool>(
  TvHomeGenreRows.new,
);

class TvHomeGenreRows extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.tvHomeGenreRows ?? true;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.tvHomeGenreRows = value);
  }
}
