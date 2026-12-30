import 'dart:io';

import 'package:flutter/services.dart';
import 'package:mangayomi/utils/error_toast.dart';

typedef OpenedFile = ({String name, String? path, String? error, int? size});

/// A content: film has one file position, so only one player opens it
bool isLentFilm(String resource) => resource.startsWith('content:');

abstract final class OpenedFiles {
  static const _channel = MethodChannel('com.kodjodevf.mangayomi.opened_files');

  static List<OpenedFile> _files(List<Map>? taken) => [
    for (final file in taken ?? const <Map>[])
      (
        name: file['name'] as String? ?? '',
        path: file['path'] as String?,
        error: file['error'] as String?,
        size: int.tryParse(file['size'] as String? ?? ''),
      ),
  ];

  static Future<List<OpenedFile>> pick(
    List<String> extensions, {
    required List<String> inPlace,
  }) async => _files(
    await _channel.invokeListMethod<Map>('pick', {
      'extensions': extensions,
      'inPlace': inPlace,
    }),
  );

  static Future<({int size, Uint8List bytes})?> readLent(
    String address,
    int start,
    int most,
  ) async {
    final part = await _channel.invokeMapMethod<String, Object>('read', {
      'address': address,
      'start': start,
      'most': most,
    });
    return part == null
        ? null
        : (size: part['size']! as int, bytes: part['bytes']! as Uint8List);
  }

  static void listen(void Function(List<OpenedFile> files) onFiles) {
    if (!Platform.isIOS && !Platform.isAndroid && !Platform.isMacOS) return;
    Future<void> take() async {
      try {
        final files = _files(await _channel.invokeListMethod<Map>('take'));
        if (files.isNotEmpty) onFiles(files);
      } catch (e, stack) {
        recordError(e, stack: stack, source: 'open in');
      }
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'opened') await take();
    });
    take();
  }
}
