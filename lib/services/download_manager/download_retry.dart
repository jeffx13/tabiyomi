import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:mangayomi/services/download_manager/download_failure.dart';
import 'package:mangayomi/services/source_failure.dart';

class RateLimitedException implements Exception {
  final int statusCode;
  final Duration? retryAfter;

  const RateLimitedException(this.statusCode, {this.retryAfter});

  static RateLimitedException? fromResponse(
    int statusCode,
    String? retryAfter,
  ) {
    if (statusCode != 429 && statusCode != 503) return null;
    return RateLimitedException(
      statusCode,
      retryAfter: parseRetryAfter(retryAfter),
    );
  }

  @override
  String toString() =>
      'RateLimitedException: status $statusCode'
      '${retryAfter == null ? '' : ', retry after ${retryAfter!.inSeconds} s'}';
}

Duration? parseRetryAfter(String? value, {DateTime? now}) {
  if (value == null) return null;
  final trimmed = value.trim();
  final seconds = int.tryParse(trimmed);
  if (seconds != null) return Duration(seconds: max(0, seconds));
  try {
    final wait = HttpDate.parse(trimmed).difference(now ?? DateTime.now());
    return wait.isNegative ? Duration.zero : wait;
  } on FormatException {
    return null;
  } on HttpException {
    return null;
  }
}

({Duration? asked})? tooManyRequests(Object error) =>
    switch (downloadFailureCause(error)) {
      SourceFailure(problem: SourceProblem.busy, :final retryAfter) => (
        asked: parseRetryAfter(retryAfter),
      ),
      RateLimitedException(:final statusCode, :final retryAfter)
          when statusCode == 429 || retryAfter != null =>
        (asked: retryAfter),
      _ => null,
    };

Duration? tryAgainAfter(int tries, Object error) {
  const waits = [
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 15),
  ];
  final most = switch (sourceProblem(downloadFailureCause(error))) {
    SourceProblem.noConnection ||
    SourceProblem.siteNotFound ||
    SourceProblem.siteDown ||
    SourceProblem.timedOut ||
    SourceProblem.busy => waits.length,
    SourceProblem.extension || SourceProblem.empty => 1,
    SourceProblem.browserCheck ||
    SourceProblem.refused ||
    SourceProblem.pageMissing => 0,
  };
  return tries > most ? null : waits[tries - 1];
}

Duration restAfter(int times, Duration? asked) {
  const steps = [1, 2, 5, 10, 20, 30];
  final own = Duration(minutes: steps[min(times, steps.length) - 1]);
  if (asked == null || asked == Duration.zero) return own;
  return times == 1 || asked > own ? asked : own;
}

const rateLimitedAttempts = 6;

const maxRetryDelay = Duration(seconds: 60);

Duration retryDelay(int attempt, {Duration? retryAfter}) {
  if (retryAfter != null) {
    return retryAfter > maxRetryDelay ? maxRetryDelay : retryAfter;
  }
  final ms = 500 * pow(2, max(0, attempt - 1)).toInt();
  return Duration(milliseconds: min(ms, 16000));
}

Future<T> withRetry<T>(
  Future<T> Function() operation,
  int maxRetries,
  Object Function(int attempts, Object error) exhausted, {
  Duration? timeout,
}) async {
  var attempts = 0;
  while (true) {
    try {
      attempts++;
      final attempt = operation();
      return await (timeout == null ? attempt : attempt.timeout(timeout));
    } catch (e) {
      final limited = e is RateLimitedException ? e : null;
      final allowed = limited != null
          ? max(maxRetries, rateLimitedAttempts)
          : maxRetries;
      if (attempts >= allowed) throw exhausted(attempts, e);
      await Future.delayed(
        retryDelay(attempts, retryAfter: limited?.retryAfter),
      );
    }
  }
}

Future<T> retryDownload<T>(Future<T> Function() operation, int maxRetries) =>
    withRetry(
      operation,
      maxRetries,
      (attempts, e) =>
          DownloadPoolException('Operation failed after $attempts attempts', e),
    );
