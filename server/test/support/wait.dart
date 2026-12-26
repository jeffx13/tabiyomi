import 'dart:async';

import 'package:test/test.dart';

Future<void> waitUntil(FutureOr<bool> Function() done, String what) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!await done()) {
    if (DateTime.now().isAfter(deadline)) fail('Waited for $what');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}
