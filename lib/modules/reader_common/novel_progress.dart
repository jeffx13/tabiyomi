import 'dart:math' as math;

bool readToEnd(double offset, double maxOffset) => offset >= maxOffset - 1;

/// "1" is what mark read/unread writes, not a place
double savedFraction(String? saved) {
  if (saved == '1') return 0;
  return (double.tryParse(saved ?? '') ?? 0).clamp(0.0, 1.0);
}

String savedPosition(double offset, double maxOffset) {
  final fraction = offset / maxOffset;
  return fraction.isFinite && (fraction * 100).round() > 0
      ? fraction.toString()
      : '1';
}

double _weight(String paragraph) => paragraph.length + 40.0;

double paragraphStartFraction(List<String> paragraphs, int index) {
  if (paragraphs.isEmpty) return 0;
  var before = 0.0, total = 0.0;
  for (var i = 0; i < paragraphs.length; i++) {
    if (i < index) before += _weight(paragraphs[i]);
    total += _weight(paragraphs[i]);
  }
  return before / total;
}

int paragraphAtFraction(List<String> paragraphs, double fraction) {
  if (paragraphs.isEmpty) return 0;
  final total = paragraphs.fold(0.0, (sum, p) => sum + _weight(p));
  final target = fraction.clamp(0.0, 1.0) * total;
  var end = 0.0;
  for (var i = 0; i < paragraphs.length; i++) {
    end += _weight(paragraphs[i]);
    if (target < end) return i;
  }
  return math.max(0, paragraphs.length - 1);
}
