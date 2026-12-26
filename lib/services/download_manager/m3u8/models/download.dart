import 'package:mangayomi/models/manga.dart';

class DownloadComplete {}

class DownloadProgress {
  final int completed;
  final int total;
  bool isCompleted;
  ItemType itemType;

  final int? bytes, totalBytes;

  DownloadProgress(
    this.completed,
    this.total,
    this.itemType, {
    this.isCompleted = false,
    this.bytes,
    this.totalBytes,
  });

  @override
  String toString() {
    return 'DownloadProgress(completed: $completed, total: $total, isCompleted: $isCompleted)';
  }
}
