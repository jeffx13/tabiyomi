import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:mangayomi/services/download_manager/download_failure.dart';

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
