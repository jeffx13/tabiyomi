import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

class _CacheMetadata {
  final String path;
  final int size;
  final DateTime lastAccessed;

  _CacheMetadata({
    required this.path,
    required this.size,
    required this.lastAccessed,
  });
}

class ImageCacheEviction {
  static const _maxCacheSize = 500 * 1024 * 1024;
  static final Map<String, DateTime> _lastEvictionCheck = {};
  static const _evictionThrottleInterval = Duration(minutes: 10);
  static bool _isEvicting = false;

  static Future<int> getCacheSize(Directory cacheDir) async {
    if (!await cacheDir.exists()) return 0;

    int totalSize = 0;
    try {
      await for (final entity in cacheDir.list(recursive: true)) {
        if (entity is File) {
          totalSize += await entity.length();
        }
      }
    } catch (_) {}
    return totalSize;
  }

  static void evictOldestIfNeededThrottled(Directory cacheDir) {
    final now = DateTime.now();
    final lastCheck = _lastEvictionCheck[cacheDir.path];
    if (lastCheck != null &&
        now.difference(lastCheck) < _evictionThrottleInterval) {
      return;
    }
    _lastEvictionCheck[cacheDir.path] = now;
    unawaited(evictOldestIfNeeded(cacheDir));
  }

  static Future<void> evictOldestIfNeeded(Directory cacheDir) async {
    if (_isEvicting) return;
    _isEvicting = true;
    try {
      final size = await getCacheSize(cacheDir);
      if (size <= _maxCacheSize) return;

      final List<_CacheMetadata> files = [];
      await for (final entity in cacheDir.list(recursive: true)) {
        if (entity is File && !entity.path.endsWith('.part')) {
          try {
            final stat = await entity.stat();
            final lastTime = stat.accessed.isAfter(stat.modified)
                ? stat.accessed
                : stat.modified;
            files.add(
              _CacheMetadata(
                path: entity.path,
                size: stat.size,
                lastAccessed: lastTime,
              ),
            );
          } catch (_) {}
        }
      }

      files.sort((a, b) => a.lastAccessed.compareTo(b.lastAccessed));

      int currentSize = size;
      for (final file in files) {
        if (currentSize <= _maxCacheSize) break;
        try {
          final f = File(file.path);
          if (await f.exists()) {
            await f.delete();
            currentSize -= file.size;
          }
        } catch (e) {
          if (kDebugMode) print('Failed to delete cache file: $e');
        }
      }
    } catch (e) {
      if (kDebugMode) print('Error during cache eviction: $e');
    } finally {
      _isEvicting = false;
    }
  }
}
