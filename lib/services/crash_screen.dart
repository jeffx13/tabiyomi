import 'package:mangayomi/services/crash_native.dart';
import 'package:mangayomi/services/crash_report.dart';

/// First segment only, ids and extras show what was read
void recordCrashScreen(String? location) {
  final segments = (location ?? '').split('?').first.split('/');
  final first = segments.where((e) => e.isNotEmpty).firstOrNull;
  final screen = location == null ? null : (first == null ? '/' : '/$first');
  CrashReports.screen = screen;
  NativeCrashHandler.setContext(screen ?? '');
}
