import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/local_books/scan_downloads.dart';
import 'package:mangayomi/services/local_books/scan_report.dart';
import 'package:mangayomi/services/local_books/unreadable_books.dart';

class ScanRun {
  ScanRun(
    this.ref, {
    required this.downloads,
    required this.books,
    required this.lastMissing,
    required this.asked,
  });

  final Ref ref;
  final ScanDownloads downloads;
  final UnreadableBooks books;

  final Set<String> lastMissing;

  final bool asked;

  final reachable = <String>{};

  final ahead = <String?, Set<String>>{};

  final seen = <String>{};
  final unsure = <String>{};
  final titleCounts = <String, int>{};

  final folders = <FolderReport>[];

  final unreadable = <UnreadableFile>[];

  final unreachable = <String>[];

  final badDetails = <String>[];

  Object? coverError;

  bool syncedMeanwhile = false;
}
