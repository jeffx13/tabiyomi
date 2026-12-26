import 'dart:math';

import 'package:flutter/painting.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';

String commentDelayLabel(AppLocalizations l10n, double seconds) {
  final size = seconds.abs();
  final text = l10n.seconds_short(size == size.round() ? size.round() : size);
  return switch (seconds) {
    0 => text,
    > 0 => '+$text',
    _ => '-$text',
  };
}

String shortQualityLabel(String raw) {
  final lower = raw.toLowerCase();
  final res = RegExp(r'(\d{3,4})\s*p?').firstMatch(lower)?.group(1);
  final tag = lower.contains('sub')
      ? 'sub'
      : lower.contains('dub')
      ? 'dub'
      : null;
  if (res != null && tag != null) return '$res-$tag';
  if (res != null) return '${res}p';
  return raw;
}

String shortTrackLabel(String raw) {
  var trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  if (trimmed.startsWith('[')) {
    final closing = trimmed.indexOf(']');
    if (closing > 1) {
      trimmed = trimmed.substring(1, closing).trim();
    } else {
      trimmed = trimmed.substring(1).trim();
    }
  } else if (trimmed.startsWith('(')) {
    final closing = trimmed.indexOf(')');
    if (closing > 1) {
      trimmed = trimmed.substring(1, closing).trim();
    } else {
      trimmed = trimmed.substring(1).trim();
    }
  }
  final clean = trimmed.split(RegExp(r'[\(\[\-·]')).first.trim();
  final candidate = clean.isNotEmpty ? clean : trimmed;
  if (candidate.length > 7) {
    return candidate.substring(0, 6);
  }
  return candidate;
}

String trackName(String label) =>
    label == 'None' ? '' : label.split(RegExp(' · |,')).first;

String fitLabel(AppLocalizations l10n, BoxFit fit) => switch (fit) {
  BoxFit.contain => l10n.scale_type_fit_screen,
  BoxFit.cover => l10n.scale_type_fill_screen,
  BoxFit.fill => l10n.scale_type_stretch,
  BoxFit.fitHeight => l10n.scale_type_fit_height,
  BoxFit.fitWidth => l10n.scale_type_fit_width,
  BoxFit.scaleDown => l10n.scale_type_shrink,
  BoxFit.none => l10n.scale_type_original_size,
};

const videoFits = [
  BoxFit.contain,
  BoxFit.cover,
  BoxFit.fill,
  BoxFit.fitHeight,
  BoxFit.fitWidth,
  BoxFit.scaleDown,
  BoxFit.none,
];

Size shownSize(BoxFit fit, Size video, Size screen) {
  final Size(:width, :height) = applyBoxFit(fit, video, screen).destination;
  return Size(min(width, screen.width), min(height, screen.height));
}

BoxFit nextFit(BoxFit fit, Size video, Size screen) {
  Object look(BoxFit f) {
    final FittedSizes(:source, :destination) = applyBoxFit(f, video, screen);
    return [
      for (final s in [source, destination])
        '${s.width.round()}x${s.height.round()}',
    ].join(' ');
  }

  final fits = <Object, BoxFit>{};
  for (final f in videoFits) {
    fits.putIfAbsent(look(f), () => f);
  }
  final looks = fits.keys.toList();
  return fits[looks[(looks.indexOf(look(fit)) + 1) % looks.length]]!;
}
