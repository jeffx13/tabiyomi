import 'dart:io';

abstract interface class WrappedFailure implements Exception {
  String get message;
  Object? get originalError;
}

String downloadFailureReason(Object error) {
  final cause = downloadFailureCause(error);
  return cause is WrappedFailure ? cause.message : cause.toString();
}

bool isDiskFull(Object error) {
  final cause = downloadFailureCause(error);
  final code = cause is FileSystemException ? cause.osError?.errorCode : null;
  // 28 is ENOSPC. 112 and 39 are Windows' two disk full codes
  return Platform.isWindows ? code == 112 || code == 39 : code == 28;
}

Object downloadFailureCause(Object error) {
  var cause = error;
  while (cause is WrappedFailure && cause.originalError != null) {
    cause = cause.originalError!;
  }
  return cause;
}

class DownloadPoolException implements WrappedFailure {
  @override
  final String message;
  @override
  final dynamic originalError;

  DownloadPoolException(this.message, [this.originalError]);

  @override
  String toString() =>
      'DownloadPoolException: $message${originalError != null ? ' ($originalError)' : ''}';
}
