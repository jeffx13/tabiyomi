import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/error_toast.dart';

Future<void> launchStep(String source, FutureOr<void> Function() step) async {
  try {
    await step();
  } catch (error, stack) {
    recordError(error, stack: stack, source: source);
  }
}

class LaunchQueue {
  static const patience = Duration(seconds: 3);

  Future<void> _last = Future.value();

  void add(String source, FutureOr<void> Function() step) {
    _last = _last.then((_) async {
      await Future<void>(() {});
      await launchStep(source, step).timeout(patience, onTimeout: () {});
    });
  }
}

final launchQueueProvider = Provider((ref) => LaunchQueue());
