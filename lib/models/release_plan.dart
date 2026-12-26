import 'dart:convert';

class ReleasePlan {
  const ReleasePlan(this.days, {this.minute, this.every = 1, this.from = 0});

  static const nothingMore = ReleasePlan({});

  final Set<int> days;

  final int? minute;

  final int every;
  final int from;

  /// 1970-01-01 was a Thursday
  bool keeps(int day, {required int since}) =>
      days.contains((day + 3) % 7 + 1) &&
      ((day + 3) ~/ 7 - (since + 3) ~/ 7) % every == 0;

  static ReleasePlan? decode(String? kept) {
    if (kept == null) return null;
    final json = jsonDecode(kept) as Map<String, dynamic>;
    return ReleasePlan(
      {...(json['days'] as List).cast<int>()},
      minute: json['minute'] as int?,
      every: json['every'] as int? ?? 1,
      from: json['from'] as int? ?? 0,
    );
  }

  String encode() => jsonEncode({
    'days': [...days]..sort(),
    'minute': ?minute,
    if (every > 1) ...{'every': every, 'from': from},
  });
}
