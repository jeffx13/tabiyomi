import 'dart:io';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/whole_file.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

abstract final class OwnFonts {
  static const extensions = ['ttf', 'otf', 'woff2'];

  static const _prefix = 'own:';

  static Set<String> _files = {};

  static String id(String file) => '$_prefix$file';

  static String? fileOf(String font) =>
      font.startsWith(_prefix) ? font.substring(_prefix.length) : null;

  static String present(String font) => switch (fileOf(font)) {
    final file? when !_files.contains(file) => 'original',
    _ => font,
  };

  static String label(String file) => p.basenameWithoutExtension(file);

  static Future<Directory> folder() async => Directory(
    p.join((await getApplicationSupportDirectory()).path, 'fonts', 'own'),
  );

  static Future<List<String>> load() async {
    final dir = await folder();
    final files = <String>[
      if (await dir.exists())
        await for (final f in dir.list())
          if (f is File && _isFontName(f.path)) p.basename(f.path),
    ]..sort(compareAsciiLowerCase);
    _files = files.toSet();
    return files;
  }

  static bool _isFontName(String path) => extensions.contains(
    p.extension(path).toLowerCase().replaceFirst('.', ''),
  );

  static bool isFont(Uint8List head) {
    if (head.length < 4) return false;
    final tag = String.fromCharCodes(head, 0, 4);
    return const {
      'OTTO',
      'true',
      'wOF2',
      'ttcf',
      '\x00\x01\x00\x00',
    }.contains(tag);
  }

  static Future<String?> add(File picked, String name) async {
    final bytes = await picked.readAsBytes();
    if (!isFont(bytes) || !_isFontName(name)) return null;
    final dir = await folder();
    await dir.create(recursive: true);
    // The page server rejects ".." in names
    final file = p.basename(name).replaceAll(RegExp(r'\.{2,}'), '.');
    await File(p.join(dir.path, file)).writeWhole(bytes);
    await load();
    return file;
  }

  static Future<void> remove(String file) async {
    final f = File(p.join((await folder()).path, file));
    if (await f.exists()) await f.delete();
    await load();
  }

  static final _shown = <String, Future<String>>{};

  static Future<String> family(String file) => _shown[file] ??= () async {
    final family = 'own-$file';
    final bytes = await File(p.join((await folder()).path, file)).readAsBytes();
    try {
      await (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    } catch (_) {}
    return family;
  }();

  static void forget(String file) => _shown.remove(file);
}

final ownFontsProvider = FutureProvider<List<String>>((ref) => OwnFonts.load());
