import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:mangayomi/services/reader/decoded_image_budget.dart';

@immutable
class MemorySample {
  const MemorySample({
    required this.rssBytes,
    required this.imageCacheBytes,
    required this.imageCacheMaxBytes,
    required this.imageCacheCount,
    required this.imageCacheMaxCount,
    required this.liveImages,
    this.decodedBytes = 0,
    this.decodedCount = 0,
    this.decodedMaxBytes = 0,
  });

  final int rssBytes;

  final int imageCacheBytes;
  final int imageCacheMaxBytes;

  final int imageCacheCount;
  final int imageCacheMaxCount;

  final int liveImages;

  final int decodedBytes;
  final int decodedCount;
  final int decodedMaxBytes;

  double get cacheFullness =>
      imageCacheMaxBytes == 0 ? 0 : imageCacheBytes / imageCacheMaxBytes;

  bool get atCeiling => cacheFullness >= 0.95;

  static MemorySample take() {
    final cache = PaintingBinding.instance.imageCache;
    return MemorySample(
      rssBytes: _rss(),
      imageCacheBytes: cache.currentSizeBytes,
      imageCacheMaxBytes: cache.maximumSizeBytes,
      imageCacheCount: cache.currentSize,
      imageCacheMaxCount: cache.maximumSize,
      liveImages: cache.liveImageCount,
      decodedBytes: DecodedImageBudget.instance.totalBytes,
      decodedCount: DecodedImageBudget.instance.count,
      decodedMaxBytes: DecodedImageBudget.instance.maxBytes,
    );
  }

  static int _rss() {
    try {
      return ProcessInfo.currentRss;
    } catch (_) {
      return 0;
    }
  }
}

@immutable
class MemoryStats {
  const MemoryStats({
    this.samples = 0,
    this.atCeiling = 0,
    this.peakRssBytes = 0,
    this.peakCacheBytes = 0,
    this.peakCacheCount = 0,
    this.peakDecodedBytes = 0,
    this.latest,
  });

  final int samples;
  final int atCeiling;
  final int peakRssBytes;
  final int peakCacheBytes;
  final int peakCacheCount;
  final int peakDecodedBytes;
  final MemorySample? latest;

  double get ceilingShare => samples == 0 ? 0 : atCeiling / samples;

  MemoryStats add(MemorySample sample) => MemoryStats(
    samples: samples + 1,
    atCeiling: atCeiling + (sample.atCeiling ? 1 : 0),
    peakRssBytes: sample.rssBytes > peakRssBytes
        ? sample.rssBytes
        : peakRssBytes,
    peakCacheBytes: sample.imageCacheBytes > peakCacheBytes
        ? sample.imageCacheBytes
        : peakCacheBytes,
    peakCacheCount: sample.imageCacheCount > peakCacheCount
        ? sample.imageCacheCount
        : peakCacheCount,
    peakDecodedBytes: sample.decodedBytes > peakDecodedBytes
        ? sample.decodedBytes
        : peakDecodedBytes,
    latest: sample,
  );
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  const mb = 1 << 20;
  if (bytes < 1024) return '$bytes B';
  if (bytes < mb) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  final megabytes = bytes / mb;
  return megabytes >= 100
      ? '${megabytes.toStringAsFixed(0)} MB'
      : '${megabytes.toStringAsFixed(1)} MB';
}

class MemoryProbe extends ChangeNotifier {
  static const interval = Duration(seconds: 1);
  Timer? _timer;
  MemoryStats _stats = const MemoryStats();

  MemoryStats get stats => _stats;
  bool get isRunning => _timer != null;

  void start() {
    if (_timer != null) return;
    sample();
    _timer = Timer.periodic(interval, (_) => sample());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  void sample() {
    _stats = _stats.add(MemorySample.take());
    notifyListeners();
  }

  void reset() {
    _stats = const MemoryStats();
    notifyListeners();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
