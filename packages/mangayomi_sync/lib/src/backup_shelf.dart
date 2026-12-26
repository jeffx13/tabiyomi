import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'validation.dart';

/// Shaped as a probe so hosts without backups still answer it
Map<String, dynamic> backupRequest(Map<String, Object?> request) => {
  'since': 9007199254740991,
  'probe': true,
  'backup': request,
};

class KeptBackup {
  const KeptBackup({
    required this.device,
    required this.deviceName,
    required this.name,
    required this.size,
    required this.sha256,
    required this.madeAt,
  });

  factory KeptBackup.fromJson(Map<String, dynamic> json) => KeptBackup(
    device: json['device'] as String,
    deviceName: json['deviceName'] as String,
    name: json['name'] as String,
    size: json['size'] as int,
    sha256: json['sha256'] as String,
    madeAt: json['madeAt'] as int,
  );

  final String device;

  final String deviceName;
  final String name;
  final int size;
  final String sha256;

  final int madeAt;

  Map<String, Object?> toJson() => {
    'device': device,
    'deviceName': deviceName,
    'name': name,
    'size': size,
    'sha256': sha256,
    'madeAt': madeAt,
  };
}

class BackupShelf {
  BackupShelf(
    this.root, {
    this.maxBytes = defaultMaxBytes,
    this.keep = 5,
    int Function()? clock,
  }) : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  static const defaultMaxBytes = 256 * 1024 * 1024;

  static const partBytes = 1024 * 1024;

  final Directory root;

  final int maxBytes;
  final int keep;
  final int Function() _clock;

  final _finishing = <String, Future<Map<String, Object?>>>{};

  static final _device = RegExp(r'^[0-9A-F]{64}$');
  static final _name = RegExp(r'^[\w .()\-]{1,120}\.backup$');
  static final _hash = RegExp(r'^[0-9a-f]{64}$');

  Future<Map<String, Object?>> handle(
    Object? request, {
    required String device,
    required String deviceName,
  }) async {
    if (request is! Map) throw SyncRequestInvalid('backup');
    return switch (request['op']) {
      'list' => {
        'files': [
          for (final file in await list())
            {...file.toJson(), 'yours': file.device == device},
        ],
      },
      'put' => await _put(request, _checked(_device, device), deviceName),
      'get' => await _get(request),
      _ => const {},
    };
  }

  Future<List<KeptBackup>> list() async {
    final files = <KeptBackup>[];
    if (await root.exists()) {
      await for (final folder in root.list()) {
        final device = _last(folder.path);
        if (folder is Directory && _device.hasMatch(device)) {
          files.addAll(await _kept(device));
        }
      }
    }
    return files..sort(_newestFirst);
  }

  File fileOf(KeptBackup backup) =>
      File('${root.path}/${backup.device}/${backup.name}');

  Future<bool> delete(String device, String name) async {
    final path = '${root.path}/${_checked(_device, device)}';
    final file = File('$path/${_checked(_name, name)}');
    final existed = await file.exists();
    if (existed) await file.delete();
    final about = File('${file.path}.json');
    if (await about.exists()) await about.delete();
    final folder = Directory(path);
    if (await folder.exists() && await folder.list().isEmpty) {
      await folder.delete();
    }
    return existed;
  }

  static String _checked(RegExp pattern, Object? value) {
    if (value is String && pattern.hasMatch(value)) return value;
    throw SyncRequestInvalid('backup');
  }

  static int _count(Object? value) {
    if (value is int && value >= 0) return value;
    throw SyncRequestInvalid('backup');
  }

  static String _last(String path) => path.split(RegExp(r'[/\\]')).last;

  static int _newestFirst(KeptBackup a, KeptBackup b) {
    final byTime = b.madeAt.compareTo(a.madeAt);
    return byTime != 0 ? byTime : b.name.compareTo(a.name);
  }

  Future<List<KeptBackup>> _kept(String device) async {
    final folder = Directory('${root.path}/$device');
    if (!await folder.exists()) return [];
    final kept = <KeptBackup>[];
    await for (final about in folder.list()) {
      if (about is! File || !about.path.endsWith('.backup.json')) continue;
      final path = about.path.substring(0, about.path.length - '.json'.length);
      try {
        final file = KeptBackup.fromJson({
          ...jsonDecode(await about.readAsString()) as Map<String, dynamic>,
          'device': device,
          'name': _last(path),
        });
        if (await File(path).length() == file.size) kept.add(file);
      } on FileSystemException {
        continue;
      } on FormatException {
        continue;
      }
    }
    return kept..sort(_newestFirst);
  }

  Future<Map<String, Object?>> _put(
    Map request,
    String device,
    String deviceName,
  ) async {
    final name = _checked(_name, request['name']);
    final hash = _checked(_hash, request['sha256']);
    final size = _count(request['size']);
    final madeAt = min(
      _count(request['madeAt']),
      // A clock years ahead would keep its backup forever
      _clock() + const Duration(days: 1).inMilliseconds,
    );
    if (size == 0) throw SyncRequestInvalid('backup');
    if (size > maxBytes) return {'tooLarge': maxBytes};
    if ((await _kept(device)).any((file) => file.sha256 == hash)) {
      return const {'done': true};
    }

    final folder = Directory('${root.path}/$device');
    await folder.create(recursive: true);
    final part = File('${folder.path}/$hash.part');
    await for (final other in folder.list()) {
      if (other is File &&
          other.path.endsWith('.part') &&
          _last(other.path) != '$hash.part' &&
          !_finishing.containsKey('${folder.path}/${_last(other.path)}')) {
        await other.delete();
      }
    }

    var have = part.existsSync() ? part.lengthSync() : 0;
    if (have > size) {
      part.deleteSync();
      have = 0;
    }
    if (request['data'] case final Object data) {
      final List<int> bytes;
      try {
        bytes = base64Decode(data as String);
      } catch (_) {
        throw SyncRequestInvalid('backup.data');
      }
      // No await between check and append, so a resent part is taken once
      have = part.existsSync() ? part.lengthSync() : 0;
      if (request['offset'] == have && bytes.length <= size - have) {
        part.writeAsBytesSync(bytes, mode: FileMode.append);
        have += bytes.length;
      }
    }
    if (have < size) return {'have': have};
    return _finishing[part.path] ??=
        _finish(
          part,
          device,
          KeptBackup(
            device: device,
            deviceName: deviceName,
            name: name,
            size: size,
            sha256: hash,
            madeAt: madeAt,
          ),
        ).whenComplete(() {
          // Returning the removed future would make it wait on itself
          _finishing.remove(part.path);
        });
  }

  Future<Map<String, Object?>> _finish(
    File part,
    String device,
    KeptBackup file,
  ) async {
    final digest = await sha256.bind(part.openRead()).first;
    if (digest.toString() != file.sha256) {
      await part.delete();
      return const {'damaged': true, 'have': 0};
    }
    final path = '${part.parent.path}/${file.name}';
    await File('$path.json').writeAsString(
      jsonEncode({
        'deviceName': file.deviceName,
        'size': file.size,
        'sha256': file.sha256,
        'madeAt': file.madeAt,
      }),
      flush: true,
    );
    await part.rename(path);
    // Never delete the new one, even if its clock is behind
    final others = (await _kept(device)).where((old) => old.name != file.name);
    for (final old in others.skip(keep - 1)) {
      try {
        await delete(device, old.name);
      } on FileSystemException {
        // Windows can't delete a file being read, the next upload gets it
      }
    }
    return const {'done': true};
  }

  Future<Map<String, Object?>> _get(Map request) async {
    final device = _checked(_device, request['device']);
    final name = _checked(_name, request['name']);
    final offset = _count(request['offset']);
    final file = File('${root.path}/$device/$name');
    if (!await file.exists()) return const {'missing': true};
    final reader = await file.open();
    try {
      final size = await reader.length();
      await reader.setPosition(min(offset, size));
      return {'size': size, 'data': base64Encode(await reader.read(partBytes))};
    } finally {
      await reader.close();
    }
  }
}
