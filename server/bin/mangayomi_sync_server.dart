import 'dart:io';

import 'package:mangayomi_sync_server/src/cli.dart';

Future<void> main(List<String> args) async {
  exitCode = await runCli(args);
  // The native library has its own threads, so exit without waiting
  await stdout.flush();
  exit(exitCode);
}
