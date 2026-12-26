import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/utils/log/log.dart';

class SourceCodeError {
  const SourceCodeError({
    required this.what,
    required this.message,
    required this.stack,
  });

  final String what;
  final String message;
  final String stack;

  @override
  String toString() => '$what: $message\n\n$stack';
}

class SourceCodeErrors {
  SourceCodeErrors._();

  static final notifier = ValueNotifier<Map<int, SourceCodeError>>(const {});

  static SourceCodeError? of(int? sourceId) =>
      sourceId == null ? null : notifier.value[sourceId];

  static void report(
    Source source,
    String what,
    Object error,
    StackTrace stack,
  ) {
    Logger.add(
      LoggerLevel.error,
      '$what of ${source.name} (${source.lang}) failed: $error',
    );
    debugPrint('[${source.name} ${source.lang}] $what failed: $error\n$stack');
    final id = source.id;
    if (id == null) return;
    final next = SourceCodeError(
      what: what,
      message: error.toString(),
      stack: stack.toString(),
    );
    final current = notifier.value[id];
    if (current?.what == next.what && current?.message == next.message) return;
    // Called during build, so notify in a microtask
    scheduleMicrotask(() => notifier.value = {...notifier.value, id: next});
  }

  static void clear(int? sourceId) {
    if (sourceId == null || !notifier.value.containsKey(sourceId)) return;
    scheduleMicrotask(
      () => notifier.value = {...notifier.value}..remove(sourceId),
    );
  }
}
