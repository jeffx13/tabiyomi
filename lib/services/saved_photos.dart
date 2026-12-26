import 'package:flutter/services.dart';

abstract final class SavedPhotos {
  static const _channel = MethodChannel('com.kodjodevf.mangayomi.photos');

  static Future<String> save(Uint8List bytes) async {
    try {
      return await _channel.invokeMethod<String>('save', bytes) ?? 'failed';
    } catch (_) {
      return 'failed';
    }
  }
}
