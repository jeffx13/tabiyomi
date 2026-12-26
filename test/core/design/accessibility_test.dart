import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where(
        (f) =>
            f.path.endsWith('.dart') &&
            !f.path.endsWith('.g.dart') &&
            !f.path.endsWith('.freezed.dart'),
      )
      .toList();

  test('every IconButton in lib has a tooltip', () {
    final call = RegExp(r'\bIconButton(?:\.(?!styleFrom\b)\w+)?\(');
    final offenders = <String>[];
    for (final file in files) {
      final source = file.readAsStringSync();
      for (final match in call.allMatches(source)) {
        final body = _arguments(source, match.end);
        if (body.contains('tooltip:')) continue;
        final line = '\n'.allMatches(source.substring(0, match.start)).length;
        offenders.add('${file.path}:${line + 1}');
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'Give each IconButton a tooltip: it is the label a screen reader '
          'reads and the hint a pointer shows.',
    );
  });
}

String _arguments(String source, int start) {
  var depth = 1;
  var i = start;
  while (depth > 0 && i < source.length) {
    final c = source[i];
    if (c == '(') depth++;
    if (c == ')') depth--;
    i++;
  }
  return source.substring(start, i);
}
