import 'package:flutter/foundation.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/services/download_manager/m3u8/models/download.dart';

typedef DownloadLive = ({
  int done,
  int total,
  int? bytes,
  int? totalBytes,
  double? speed,
});

final downloadLive = ValueNotifier<Map<int, DownloadLive>>(const {});

double downloadShare(Download record) {
  final live = downloadLive.value[record.id];
  if (live != null && live.total > 0) {
    return (live.done / live.total).clamp(0, 1);
  }
  final total = record.total ?? 0;
  return total > 0 ? ((record.succeeded ?? 0) / total).clamp(0, 1) : 0;
}

final _marks = <int, ({DateTime at, int bytes})>{};

void noteDownloadProgress(int id, DownloadProgress progress, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final bytes = progress.bytes;
  var speed = downloadLive.value[id]?.speed;
  if (bytes != null) {
    final mark = _marks[id];
    final since = mark == null
        ? null
        : at.difference(mark.at).inMilliseconds / 1000;
    if (mark == null || bytes < mark.bytes || since! > 10) {
      _marks[id] = (at: at, bytes: bytes);
      speed = null;
    } else if (since >= 1) {
      speed = (bytes - mark.bytes) / since;
      _marks[id] = (at: at, bytes: bytes);
    }
  }
  downloadLive.value = {
    ...downloadLive.value,
    id: (
      done: progress.completed,
      total: progress.total,
      bytes: bytes,
      totalBytes: progress.totalBytes,
      speed: speed,
    ),
  };
}

void forgetDownloadProgress(int id) {
  _marks.remove(id);
  if (!downloadLive.value.containsKey(id)) return;
  downloadLive.value = {...downloadLive.value}..remove(id);
}
