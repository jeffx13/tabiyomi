import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mangayomi/services/local_books/local_directory_access.dart';
import 'package:path/path.dart' as p;

Future<List<FileSystemEntity>> listLocalDirectory(
  Directory directory, {
  required String logContext,
  void Function(Object error)? onError,
}) async {
  var nativeFailed = false;
  if (Platform.isIOS) {
    try {
      final entries = await LocalDirectoryAccess.listDirectory(directory.path);
      if (entries != null) {
        debugPrint(
          '[LocalLibraryScanner] $logContext native iOS list: '
          'path=${directory.path}, entries=${entries.length}, '
          'preview=${entries.take(8).map((e) => '${e.type}:${p.basename(e.path)}').join(', ')}',
        );
        return entries.map((entry) {
          if (entry.isDirectory) return Directory(entry.path);
          if (entry.isFile) return File(entry.path);
          return FileSystemEntity.typeSync(entry.path) ==
                  FileSystemEntityType.directory
              ? Directory(entry.path)
              : File(entry.path);
        }).toList();
      }
    } catch (e, stackTrace) {
      nativeFailed = e is PlatformException && e.code == 'list_failed';
      debugPrint(
        '[LocalLibraryScanner] $logContext native iOS list failed: '
        'path=${directory.path}, error=$e\n$stackTrace',
      );
    }
  }

  try {
    return await directory.list(followLinks: true).toList();
  } catch (e, stackTrace) {
    if (nativeFailed) LocalDirectoryAccess.unreachable.add(directory.path);
    debugPrint(
      '[LocalLibraryScanner] $logContext list failed: '
      'path=${directory.path}, error=$e\n$stackTrace',
    );
    onError?.call(e);
    return [];
  }
}

Future<List<Directory>> localDirectories(
  List<FileSystemEntity> entities, {
  required String logContext,
}) async {
  final dirs = <Directory>[];
  for (final entity in entities) {
    if (entity is Directory ||
        await _localEntityType(entity, logContext: logContext) ==
            FileSystemEntityType.directory) {
      dirs.add(entity is Directory ? entity : Directory(entity.path));
    }
  }
  return dirs;
}

Future<List<File>> localFiles(
  List<FileSystemEntity> entities, {
  required String logContext,
}) async {
  final files = <File>[];
  for (final entity in entities) {
    if (entity is File ||
        await _localEntityType(entity, logContext: logContext) ==
            FileSystemEntityType.file) {
      files.add(entity is File ? entity : File(entity.path));
    }
  }
  return files;
}

Future<FileSystemEntityType> _localEntityType(
  FileSystemEntity entity, {
  required String logContext,
}) async {
  try {
    return await FileSystemEntity.type(entity.path, followLinks: true);
  } catch (e) {
    debugPrint(
      '[LocalLibraryScanner] $logContext entity type failed: '
      'path=${entity.path}, runtimeType=${entity.runtimeType}, error=$e',
    );
    return FileSystemEntityType.notFound;
  }
}

String debugEntityPreview(List<FileSystemEntity> entities) {
  if (entities.isEmpty) return '<empty>';
  return entities
      .take(8)
      .map((entity) => '${entity.runtimeType}:${p.basename(entity.path)}')
      .join(', ');
}
