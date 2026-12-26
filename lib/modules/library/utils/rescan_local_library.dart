import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/local_books/file_scanner.dart';

Future<void> rescanLocalLibrary(WidgetRef ref) =>
    ref.read(localScanProvider)(asked: true);
