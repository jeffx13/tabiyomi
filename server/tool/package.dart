import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:mangayomi_sync_server/src/admin.dart' show serverVersion;
import 'package:path/path.dart' as p;

Future<void> main() async {
  final root = p.dirname(p.dirname(p.fromUri(Platform.script)));
  Directory.current = root;

  final os = Platform.operatingSystem;
  final arch = _arch();
  // No version in the name, so an update unpacks over the old one
  const folder = 'mangayomi-sync-server';
  final name = '$folder-$serverVersion-$os-$arch';

  await _run('cargo', ['build', '--release'], workingDirectory: 'native');
  final out = p.join('build', 'package');
  if (Directory(out).existsSync()) Directory(out).deleteSync(recursive: true);
  await _run('dart', ['build', 'cli', '-o', out]);

  final bundle = p.join(out, 'bundle');
  final staged = Directory(p.join('dist', folder));
  if (staged.existsSync()) staged.deleteSync(recursive: true);
  staged.parent.createSync(recursive: true);
  Directory(bundle).renameSync(staged.path);

  final exe = Platform.isWindows ? '.exe' : '';
  File(p.join(staged.path, 'bin', 'mangayomi_sync_server$exe'))
      .renameSync(p.join(staged.path, 'bin', 'mangayomi-sync-server$exe'));
  // The Linux launcher may look for libdartaot under the old build name
  final aot = File(
    p.join(staged.path, 'lib', 'libdartaotmangayomi_sync_server.so'),
  );
  if (aot.existsSync()) {
    Link(p.join(staged.path, 'lib', 'libdartaotmangayomi-sync-server.so'))
        .createSync('libdartaotmangayomi_sync_server.so');
  }

  final native = switch (os) {
    'windows' => 'mangayomi_sync_server_native.dll',
    'macos' => 'libmangayomi_sync_server_native.dylib',
    _ => 'libmangayomi_sync_server_native.so',
  };
  File(p.join('native', 'target', 'release', native))
      .copySync(p.join(staged.path, 'lib', native));
  File('README.md').copySync(p.join(staged.path, 'README.md'));
  for (final name in const ['LICENSE', 'NOTICES']) {
    File(p.join('..', name)).copySync(p.join(staged.path, name));
  }

  final data = Directory.systemTemp.createTempSync('mangayomi-sync-package-');
  final server = await Process.start(
    p.join(staged.path, 'bin', 'mangayomi-sync-server$exe'),
    ['--data-dir', data.path, 'serve', '--port', '0', '--no-admin'],
  );
  final output = <String>[];
  server.stdout
      .transform(const SystemEncoding().decoder)
      .transform(const LineSplitter())
      .listen(output.add);
  final listening = server.stderr
      .transform(const SystemEncoding().decoder)
      .transform(const LineSplitter())
      .map((line) {
        output.add(line);
        return line;
      })
      .any((line) => line.contains('Listening on'))
      .timeout(const Duration(seconds: 30), onTimeout: () => false);
  final ok = await listening;
  server.kill();
  final code = await server.exitCode;
  data.deleteSync(recursive: true);
  if (!ok) {
    stderr
      ..writeln('The packaged server did not start (exit code $code):')
      ..writeAll(output.map((line) => '  $line\n'));
    exit(1);
  }

  final archive = Platform.isWindows ? '$name.zip' : '$name.tar.gz';
  final archivePath = p.join('dist', archive);
  if (File(archivePath).existsSync()) File(archivePath).deleteSync();
  if (Platform.isWindows) {
    await _run('powershell', [
      '-NoProfile',
      '-Command',
      'Compress-Archive -Path "${staged.path}" -DestinationPath "$archivePath"',
    ]);
  } else {
    await _run('tar', ['-czf', archive, folder], workingDirectory: 'dist');
  }
  stdout.writeln('Packed $archivePath');
}

String _arch() => Abi.current().toString().split('_').last;

Future<void> _run(
  String executable,
  List<String> args, {
  String? workingDirectory,
}) async {
  stdout.writeln('> $executable ${args.join(' ')}');
  final process = await Process.start(
    executable,
    args,
    workingDirectory: workingDirectory,
    mode: ProcessStartMode.inheritStdio,
    runInShell: Platform.isWindows,
  );
  final code = await process.exitCode;
  if (code != 0) {
    stderr.writeln('$executable failed ($code)');
    exit(code);
  }
}
