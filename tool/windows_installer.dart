// inno_bundle's own command expects the package name, ours is tabiyomi.exe
import 'dart:io';

import 'package:inno_bundle/builders/app_builder.dart';
import 'package:inno_bundle/builders/installer_builder.dart';
import 'package:inno_bundle/builders/script_builder.dart';
import 'package:inno_bundle/managers/inno_version_manager.dart';
import 'package:inno_bundle/models/cli_configs/inno_bundle_cli_config.dart';
import 'package:inno_bundle/models/config.dart';
import 'package:inno_bundle/models/language.dart';
import 'package:inno_bundle/utils/functions.dart';

Future<void> main(List<String> arguments) async {
  var innoExec = InnoVersionManager.resolveInnoExec();
  if (innoExec == null) {
    final versions = InnoVersionManager();
    final error = await versions.ensureDefaultVersion();
    if (error != null) {
      stderr.writeln(error);
      exit(1);
    }
    innoExec = File(versions.defaultIsccPath);
  }
  Language.loadLanguages(innoExec.path);

  final pubspec = File('pubspec.yaml');
  final yaml = readYaml(pubspec);
  final config = Config.fromJson(
    {...yaml, 'name': 'tabiyomi'},
    yaml,
    pubspecFile: pubspec,
    configFile: pubspec,
    innoExec: innoExec,
    cliConfig: InnoBundleCliConfig.parse(arguments),
  );
  final app = await AppBuilder(config).build();
  final script = await ScriptBuilder(config, app).build();
  await InstallerBuilder(config, script).build();
}
