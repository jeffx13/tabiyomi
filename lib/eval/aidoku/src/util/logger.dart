import 'package:mangayomi/utils/log/log.dart';

abstract final class AidokuLogger {
  static void printed(String line) =>
      Logger.add(LoggerLevel.warning, '[Aidoku] $line');

  static void error(
    String tag,
    String message, [
    Object? error,
    StackTrace? stackTrace,
  ]) => Logger.add(
    LoggerLevel.error,
    ['[Aidoku:$tag] $message', ?error, ?stackTrace].join('\n'),
  );
}
