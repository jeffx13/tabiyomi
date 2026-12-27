import 'dart:math';

import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';

int wholeMinutes(int seconds) =>
    seconds <= 0 ? 0 : max(1, (seconds / 60).round());

String durationText(AppLocalizations l10n, int seconds) {
  final time = Duration(minutes: wholeMinutes(seconds));
  final days = time.inDays;
  final hours = time.inHours % 24;
  final minutes = time.inMinutes % 60;
  return [
    if (days > 0) l10n.duration_days(days),
    if (hours > 0) l10n.duration_hours(hours),
    if (minutes > 0 || days + hours == 0) l10n.duration_minutes(minutes),
  ].join(' ');
}

String clockTime(Duration time) {
  String two(int n) => '$n'.padLeft(2, '0');
  final hours = time.inHours;
  final minutes = time.inMinutes % 60;
  final seconds = two(time.inSeconds % 60);
  return hours > 0 ? '$hours:${two(minutes)}:$seconds' : '$minutes:$seconds';
}

Duration? totalLength(Iterable<Chapter> chapters) {
  var total = 0;
  for (final chapter in chapters) {
    final ms = int.tryParse(chapter.duration ?? '') ?? 0;
    if (ms <= 0) return null;
    total += ms;
  }
  return Duration(milliseconds: total);
}

String listeningTime(AppLocalizations l10n, Duration time) {
  final minutes = max(1, wholeMinutes(time.inSeconds));
  if (minutes < 60) return l10n.duration_minutes(minutes);
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0
      ? l10n.duration_hours(hours)
      : l10n.book_hours_minutes(hours, rest);
}

String countdown(AppLocalizations l10n, Duration time) {
  final seconds = time.inSeconds;
  if (seconds >= 3600) {
    return listeningTime(l10n, Duration(minutes: (seconds / 60).ceil()));
  }
  return seconds < 60
      ? l10n.seconds_short(seconds)
      : l10n.minutes_seconds(seconds ~/ 60, seconds % 60);
}

String? audioTimeLeft(AppLocalizations l10n, Chapter chapter) {
  final length = totalLength([chapter]);
  final at = Duration(
    milliseconds: int.tryParse(chapter.lastPageRead ?? '') ?? 0,
  );
  return length == null ||
          (chapter.isRead ?? false) ||
          at <= const Duration(seconds: 1) ||
          at >= length
      ? null
      : l10n.audio_time_left(listeningTime(l10n, length - at));
}
