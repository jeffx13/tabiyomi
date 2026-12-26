import 'package:material_ui/material_ui.dart';

import 'alphas.dart';

const String shioriFontFamily = 'packages/shiori/Figtree';

@immutable
class ShioriNeutrals {
  const ShioriNeutrals({
    required this.lowest,
    required this.ground,
    required this.low,
    required this.base,
    required this.high,
    required this.highest,
    required this.dim,
    required this.bright,
    required this.fg,
    required this.fgMuted,
    required this.outline,
    required this.outlineVariant,
    required this.inverse,
    required this.onInverse,
  });

  final Color lowest;

  final Color ground;
  final Color low;

  final Color base;

  final Color high;
  final Color highest;
  final Color dim;
  final Color bright;

  final Color fg;

  final Color fgMuted;
  final Color outline;
  final Color outlineVariant;
  final Color inverse;
  final Color onInverse;

  static const light = ShioriNeutrals(
    lowest: Color(0xFFFFFFFF),
    ground: Color(0xFFF6F6F9),
    low: Color(0xFFF1F1F6),
    base: Color(0xFFECECF2),
    high: Color(0xFFE5E6EE),
    highest: Color(0xFFDEDFE8),
    dim: Color(0xFFD9DAE3),
    bright: Color(0xFFFFFFFF),
    fg: Color(0xFF15161D),
    fgMuted: Color(0xFF4B4D5C),
    outline: Color(0xFF777A8C),
    outlineVariant: Color(0xFFC6C8D4),
    inverse: Color(0xFF2A2B36),
    onInverse: Color(0xFFF1F1F6),
  );

  static const dark = ShioriNeutrals(
    lowest: Color(0xFF0A0B10),
    ground: Color(0xFF0F1016),
    low: Color(0xFF14151D),
    base: Color(0xFF171823),
    high: Color(0xFF20212F),
    highest: Color(0xFF292A3A),
    dim: Color(0xFF0F1016),
    bright: Color(0xFF2E3042),
    fg: Color(0xFFECEDF5),
    fgMuted: Color(0xFFA3A5B8),
    outline: Color(0xFF6E7084),
    outlineVariant: Color(0xFF34364A),
    inverse: Color(0xFFECEDF5),
    onInverse: Color(0xFF171823),
  );

  static const pureBlack = ShioriNeutrals(
    lowest: Color(0xFF000000),
    ground: Color(0xFF000000),
    low: Color(0xFF0A0A0F),
    base: Color(0xFF111118),
    high: Color(0xFF1A1B24),
    highest: Color(0xFF23242F),
    dim: Color(0xFF000000),
    bright: Color(0xFF26283A),
    fg: Color(0xFFECEDF5),
    fgMuted: Color(0xFFA3A5B8),
    outline: Color(0xFF6E7084),
    outlineVariant: Color(0xFF2C2E3F),
    inverse: Color(0xFFECEDF5),
    onInverse: Color(0xFF111118),
  );

  factory ShioriNeutrals.on(Color ground, Color ink) {
    final dark = ink.computeLuminance() > ground.computeLuminance();
    Color step(double light, double night) =>
        Color.lerp(ground, ink, dark ? night : light)!;
    final base = step(0.05, 0.1), high = step(0.125, 0.17);
    var muted = ink;
    for (var i = 18; i < 25; i++) {
      final c = Color.lerp(base, ink, i / 25)!;
      if (ShioriColors.contrast(c, high) < 4.5) continue;
      muted = c;
      break;
    }
    return ShioriNeutrals(
      lowest: ground,
      ground: ground,
      low: step(0.03, 0.06),
      base: base,
      high: high,
      highest: step(0.18, 0.24),
      dim: step(0.03, 0.06),
      bright: ground,
      fg: ink,
      fgMuted: muted,
      outline: step(0.5, 0.5),
      outlineVariant: step(0.22, 0.26),
      inverse: ink,
      onInverse: ground,
    );
  }

  static ShioriNeutrals of(Brightness brightness, {bool pureBlack = false}) =>
      brightness == Brightness.light
      ? light
      : (pureBlack ? ShioriNeutrals.pureBlack : dark);

  ColorScheme applyTo(ColorScheme scheme) => scheme.copyWith(
    surface: ground,
    onSurface: fg,
    onSurfaceVariant: fgMuted,
    surfaceDim: dim,
    surfaceBright: bright,
    surfaceContainerLowest: lowest,
    surfaceContainerLow: low,
    surfaceContainer: base,
    surfaceContainerHigh: high,
    surfaceContainerHighest: highest,
    outline: outline,
    outlineVariant: outlineVariant,
    inverseSurface: inverse,
    onInverseSurface: onInverse,
    shadow: const Color(0xFF000000),
    scrim: const Color(0xFF000000),
    surfaceTint: const Color(0x00000000),
  );
}

@immutable
class ShioriStatus {
  const ShioriStatus(this.background, this.foreground);

  final Color background;
  final Color foreground;

  static ShioriStatus lerp(ShioriStatus a, ShioriStatus b, double t) =>
      ShioriStatus(
        Color.lerp(a.background, b.background, t)!,
        Color.lerp(a.foreground, b.foreground, t)!,
      );
}

@immutable
class ShioriColors {
  const ShioriColors({
    required this.ink0,
    required this.ink1,
    required this.ink2,
    required this.ink3,
    required this.fg,
    required this.fgMuted,
    required this.hairline,
    required this.accent,
    required this.accentInk,
    required this.onAccent,
    required this.chosen,
    required this.unread,
    required this.downloaded,
    required this.offline,
    required this.completed,
    required this.read,
    required this.newChapter,
    required this.error,
  });

  final Color ink0;

  final Color ink1;

  final Color ink2;

  final Color ink3;
  final Color fg;
  final Color fgMuted;

  final Color hairline;

  final Color accent;

  final Color accentInk;

  final Color onAccent;

  final Color chosen;

  final ShioriStatus unread;
  final ShioriStatus downloaded;
  final ShioriStatus offline;
  final ShioriStatus completed;
  final ShioriStatus read;
  final ShioriStatus newChapter;
  final ShioriStatus error;

  /// By contrast, a 0.5 brightness cutoff puts white on mid tones at 2.6:1
  static Color onFill(Color fill) {
    final l = fill.computeLuminance();
    final onBlack = (l + 0.05) / 0.05;
    final onWhite = 1.05 / (l + 0.05);
    return onBlack >= onWhite
        ? const Color(0xFF000000)
        : const Color(0xFFFFFFFF);
  }

  static double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    return (la > lb ? la + 0.05 : lb + 0.05) /
        (la > lb ? lb + 0.05 : la + 0.05);
  }

  static Color legibleOn(Color accent, Color ground, {double target = 4.5}) {
    double ratio(Color c) => contrast(c, ground);

    if (ratio(accent) >= target) return accent;
    final toward = ground.computeLuminance() > 0.18
        ? const Color(0xFF000000)
        : const Color(0xFFFFFFFF);
    for (var t = 0.05; t < 1; t += 0.05) {
      final c = Color.lerp(accent, toward, t)!;
      if (ratio(c) >= target) return c;
    }
    return toward;
  }

  static Color chosenOn(Color accent, Color fg, Color ink0, Color ink1) {
    final usual = fg.computeLuminance() > ink0.computeLuminance() ? 7 : 5;
    for (final color in [accent, Color.lerp(accent, fg, 0.5)!, fg]) {
      for (final step in [
        for (var i = usual; i <= 15; i++) i,
        for (var i = usual - 1; i >= 2; i--) i,
      ]) {
        final c = Color.alphaBlend(color.withValues(alpha: step / 25), ink1);
        if (contrast(c, ink0) >= 1.12 &&
            contrast(c, ink1) >= 1.12 &&
            contrast(fg, c) >= 4.5) {
          return c;
        }
      }
    }
    return Color.alphaBlend(fg.withValues(alpha: 0.2), ink1);
  }

  factory ShioriColors.fromScheme(ColorScheme scheme, {Color? ground}) {
    final dark = scheme.brightness == Brightness.dark;
    final accent = scheme.primary;
    final ink0 = ground ?? scheme.surface;
    final grounds = [
      ink0,
      scheme.surfaceContainer,
      scheme.surfaceContainerHigh,
      scheme.surfaceContainerHighest,
    ];
    final worst = grounds.reduce(
      (a, b) => contrast(accent, a) <= contrast(accent, b) ? a : b,
    );
    return ShioriColors(
      ink0: ink0,
      ink1: grounds[1],
      ink2: grounds[2],
      ink3: grounds[3],
      fg: scheme.onSurface,
      fgMuted: scheme.onSurfaceVariant,
      hairline: scheme.onSurface.withValues(alpha: Alphas.hairline),
      accent: accent,
      accentInk: legibleOn(accent, worst),
      onAccent: onFill(accent),
      chosen: chosenOn(accent, scheme.onSurface, ink0, grounds[1]),
      unread: ShioriStatus(accent, onFill(accent)),
      downloaded: ShioriStatus(scheme.surfaceContainerHigh, scheme.onSurface),
      read: ShioriStatus(scheme.surfaceContainerHigh, scheme.onSurfaceVariant),
      offline: dark
          ? const ShioriStatus(Color(0xFF3A2F12), Color(0xFFF0BD5D))
          : const ShioriStatus(Color(0xFFFBEFD5), Color(0xFF7A5200)),
      completed: dark
          ? const ShioriStatus(Color(0xFF13301F), Color(0xFF6FD3A0))
          : const ShioriStatus(Color(0xFFDDF3E6), Color(0xFF1F6B44)),
      newChapter: dark
          ? const ShioriStatus(Color(0xFF2E1830), Color(0xFFE7A6F0))
          : const ShioriStatus(Color(0xFFF6E3F8), Color(0xFF7E2D8C)),
      error: dark
          ? const ShioriStatus(Color(0xFF3B1714), Color(0xFFFFB4AB))
          : const ShioriStatus(Color(0xFFFCE4E1), Color(0xFFA3261B)),
    );
  }

  static ShioriColors lerp(ShioriColors a, ShioriColors b, double t) =>
      ShioriColors(
        ink0: Color.lerp(a.ink0, b.ink0, t)!,
        ink1: Color.lerp(a.ink1, b.ink1, t)!,
        ink2: Color.lerp(a.ink2, b.ink2, t)!,
        ink3: Color.lerp(a.ink3, b.ink3, t)!,
        fg: Color.lerp(a.fg, b.fg, t)!,
        fgMuted: Color.lerp(a.fgMuted, b.fgMuted, t)!,
        hairline: Color.lerp(a.hairline, b.hairline, t)!,
        accent: Color.lerp(a.accent, b.accent, t)!,
        accentInk: Color.lerp(a.accentInk, b.accentInk, t)!,
        onAccent: Color.lerp(a.onAccent, b.onAccent, t)!,
        chosen: Color.lerp(a.chosen, b.chosen, t)!,
        unread: ShioriStatus.lerp(a.unread, b.unread, t),
        downloaded: ShioriStatus.lerp(a.downloaded, b.downloaded, t),
        offline: ShioriStatus.lerp(a.offline, b.offline, t),
        completed: ShioriStatus.lerp(a.completed, b.completed, t),
        read: ShioriStatus.lerp(a.read, b.read, t),
        newChapter: ShioriStatus.lerp(a.newChapter, b.newChapter, t),
        error: ShioriStatus.lerp(a.error, b.error, t),
      );
}

@immutable
class ShioriType {
  const ShioriType._({
    required this.screenTitle,
    required this.seriesTitle,
    required this.section,
    required this.card,
    required this.body,
    required this.row,
    required this.meta,
    required this.badge,
    required this.overline,
  });

  factory ShioriType.scaled(double scale, {String? fontFamily}) {
    TextStyle s(
      double size,
      FontWeight weight, {
      double tracking = 0,
      double? height,
      bool tabular = false,
    }) => TextStyle(
      fontFamily: fontFamily ?? shioriFontFamily,
      fontSize: size * scale,
      fontWeight: weight,
      letterSpacing: tracking * size * scale,
      height: height,
      fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
    );
    return ShioriType._(
      screenTitle: s(28, FontWeight.w800, tracking: -0.02),
      seriesTitle: s(22, FontWeight.w800, tracking: -0.015),
      section: s(17, FontWeight.w700),
      card: s(14, FontWeight.w600),
      body: s(15, FontWeight.w400, height: 1.45),
      row: s(14, FontWeight.w500),
      meta: s(12, FontWeight.w500, tabular: true),
      badge: s(11, FontWeight.w800, tabular: true),
      overline: s(11, FontWeight.w700, tracking: 0.12),
    );
  }

  final TextStyle screenTitle;

  final TextStyle seriesTitle;

  final TextStyle section;

  final TextStyle card;

  final TextStyle body;

  final TextStyle row;

  final TextStyle meta;

  final TextStyle badge;

  final TextStyle overline;

  static final ShioriType reference = ShioriType.scaled(1);

  static ShioriType lerp(ShioriType a, ShioriType b, double t) => ShioriType._(
    screenTitle: TextStyle.lerp(a.screenTitle, b.screenTitle, t)!,
    seriesTitle: TextStyle.lerp(a.seriesTitle, b.seriesTitle, t)!,
    section: TextStyle.lerp(a.section, b.section, t)!,
    card: TextStyle.lerp(a.card, b.card, t)!,
    body: TextStyle.lerp(a.body, b.body, t)!,
    row: TextStyle.lerp(a.row, b.row, t)!,
    meta: TextStyle.lerp(a.meta, b.meta, t)!,
    badge: TextStyle.lerp(a.badge, b.badge, t)!,
    overline: TextStyle.lerp(a.overline, b.overline, t)!,
  );
}

abstract final class ShioriSpace {
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s24 = 24;
  static const double s32 = 32;
  static const double s48 = 48;
}

abstract final class ShioriShape {
  static const double badge = 4;

  static const double cover = 6;

  static const double card = 12;

  static const double sheet = 20;

  static const double pill = 999;
}

abstract final class ShioriMotion {
  static const Duration fast = Duration(milliseconds: 120);

  static const Duration standard = Duration(milliseconds: 220);

  static const Duration enter = Duration(milliseconds: 350);

  static const Duration exitSlow = Duration(milliseconds: 500);

  static const Duration ambient = Duration(milliseconds: 1100);

  static const Curve standardCurve = Cubic(0.2, 0, 0, 1);
  static const Curve enterCurve = Cubic(0.05, 0.7, 0.1, 1);
  static const Curve exitCurve = Cubic(0.3, 0, 0.8, 0.15);

  static bool stillOf(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  static bool reducedOf(BuildContext context) =>
      stillOf(context) || (MediaQuery.maybeReduceMotionOf(context) ?? false);

  static Duration of(BuildContext context, Duration duration) =>
      reducedOf(context) ? Duration.zero : duration;
}

abstract final class ShioriScrim {
  static const Color onImage = Color(0x66000000);

  static const Color shadow = Color(0x66000000);

  static const Color underText = Color(0x99000000);

  static const Color panel = Color(0xC7000000);

  static const Color tile = Color(0xB3202024);
}

enum ShioriDensity {
  phone(minTarget: 48, rowHeight: 56, typeScale: 1),

  desktop(minTarget: 36, rowHeight: 44, typeScale: 0.94),

  tv(minTarget: 56, rowHeight: 64, typeScale: 1.33);

  const ShioriDensity({
    required this.minTarget,
    required this.rowHeight,
    required this.typeScale,
  });

  final double minTarget;

  final double rowHeight;

  final double typeScale;
}

@immutable
class ShioriTokens extends ThemeExtension<ShioriTokens> {
  ShioriTokens({required this.color, required this.density, String? fontFamily})
    : text = ShioriType.scaled(density.typeScale, fontFamily: fontFamily);

  const ShioriTokens._(this.color, this.text, this.density);

  final ShioriColors color;

  /// Not `type`, ThemeExtension uses that as its key
  final ShioriType text;
  final ShioriDensity density;

  @override
  ShioriTokens copyWith({ShioriColors? color, ShioriDensity? density}) =>
      ShioriTokens._(
        color ?? this.color,
        density == null
            ? text
            : ShioriType.scaled(
                density.typeScale,
                fontFamily: text.body.fontFamily,
              ),
        density ?? this.density,
      );

  @override
  ShioriTokens lerp(covariant ShioriTokens? other, double t) {
    if (other == null) return this;
    return ShioriTokens._(
      ShioriColors.lerp(color, other.color, t),
      ShioriType.lerp(text, other.text, t),
      t < 0.5 ? density : other.density,
    );
  }

  double scaled(double value) => value * density.typeScale;

  TextStyle get caption => text.meta.copyWith(color: color.fgMuted);

  TextStyle get groupLabel => text.overline.copyWith(color: color.fgMuted);
}

extension ShioriContext on BuildContext {
  ShioriTokens get shiori {
    final theme = Theme.of(this);
    return theme.extension<ShioriTokens>() ??
        ShioriTokens(
          color: ShioriColors.fromScheme(theme.colorScheme),
          density: ShioriDensity.phone,
        );
  }
}
