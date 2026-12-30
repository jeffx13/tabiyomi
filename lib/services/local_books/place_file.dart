import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:mangayomi/services/local_books/local_identity.dart'
    show withoutPrivate;
import 'package:mangayomi/utils/whole_file.dart';
import 'package:path/path.dart' as p;

bool isWithinAny(String path, Iterable<String> roots) {
  final file = withoutPrivate(path);
  return roots.any((root) => p.isWithin(withoutPrivate(root), file));
}

Future<({String path, bool existed})> placeFile(
  String source,
  String dir, {
  required bool temporary,
  required Set<String> notDownloaded,
}) async {
  final name = p.basenameWithoutExtension(source);
  final extension = p.extension(source);
  final size = await File(source).length();
  var target = p.join(dir, '$name$extension');
  for (var n = 2; ; n++) {
    final there = File(target);
    final offloaded =
        notDownloaded.contains(target) ||
        await File(p.join(dir, '.${p.basename(target)}.icloud')).exists();
    if (!offloaded && !await there.exists()) break;
    if (!offloaded &&
        await there.length() == size &&
        await _sameBytes(source, target)) {
      if (temporary) await _remove(source);
      return (path: target, existed: true);
    }
    target = p.join(dir, '$name ($n)$extension');
  }
  if (temporary) {
    try {
      await File(source).rename(target);
      return (path: target, existed: false);
    } on FileSystemException catch (_) {}
  }
  await File(target).copyWhole(File(source));
  if (temporary) await _remove(source);
  return (path: target, existed: false);
}

Future<bool> sameFile(String source, String other, {int? offDeviceSize}) async {
  final size = await File(source).length();
  if (offDeviceSize != null) return offDeviceSize == size;
  final there = File(other);
  return await there.exists() &&
      await there.length() == size &&
      await _sameBytes(source, other);
}

Future<bool> _sameBytes(String a, String b) async {
  final left = StreamIterator(File(a).openRead());
  final right = StreamIterator(File(b).openRead());
  try {
    var l = <int>[];
    var r = <int>[];
    while (true) {
      if (l.isEmpty && await left.moveNext()) l = left.current;
      if (r.isEmpty && await right.moveNext()) r = right.current;
      if (l.isEmpty || r.isEmpty) return l.isEmpty && r.isEmpty;
      final n = min(l.length, r.length);
      for (var i = 0; i < n; i++) {
        if (l[i] != r[i]) return false;
      }
      l = l.sublist(n);
      r = r.sublist(n);
    }
  } finally {
    await left.cancel();
    await right.cancel();
  }
}

Future<void> _remove(String path) async {
  try {
    await File(path).delete();
  } catch (_) {}
}
