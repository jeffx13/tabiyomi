import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/color_sets.dart';
import 'package:mangayomi/providers/settings_invalidation.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'flex_scheme_color_state_provider.g.dart';

typedef ColorChoice = ({int index, Color? own});

@riverpod
class FlexSchemeColorState extends _$FlexSchemeColorState {
  @override
  ColorChoice build() {
    ref.watch(settingsRowProvider);
    final settings = settingsRepository.current;
    final seed = settings.themeSeedColor;
    return (
      index: settings.flexSchemeColorIndex ?? defaultSchemeIndex,
      own: (settings.useThemeSeedColor ?? false) && seed != null
          ? Color(seed)
          : null,
    );
  }

  void setTheme(int index) {
    state = (index: index, own: null);
    settingsRepository.update(
      (s) => s
        ..flexSchemeColorIndex = index
        ..useThemeSeedColor = false,
    );
  }

  void setOwnColor(Color color) {
    state = (index: state.index, own: color);
    settingsRepository.update(
      (s) => s
        ..themeSeedColor = color.toARGB32()
        ..useThemeSeedColor = true,
    );
  }
}

class ThemeAA {
  static final List<FlexSchemeData> schemes = [
    ...FlexColor.schemesList,
    ...appColorSets,
  ];

  /// A set synced from a newer version may not exist here
  static FlexSchemeData of(ColorChoice choice) {
    if (choice.own case final color?) return ownColorScheme(color);
    final index = choice.index;
    return schemes[index >= 0 && index < schemes.length
        ? index
        : defaultSchemeIndex];
  }
}
