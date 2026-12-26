import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final todayProvider = NotifierProvider.autoDispose<Today, DateTime>(Today.new);

class Today extends Notifier<DateTime> {
  DateTime now() => DateTime.now();

  @override
  DateTime build() {
    final at = now();
    final midnight = Timer(
      DateTime(at.year, at.month, at.day + 1).difference(at),
      ref.invalidateSelf,
    );
    // Timers stop while the phone sleeps, so check again on resume
    final back = AppLifecycleListener(onResume: ref.invalidateSelf);
    ref.onDispose(() {
      midnight.cancel();
      back.dispose();
    });
    return DateTime(at.year, at.month, at.day);
  }
}
