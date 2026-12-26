import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/services/local_books/open_rules.dart';
import 'package:mangayomi/services/local_books/scan_rules.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:shiori/shiori.dart';
import 'package:url_launcher/url_launcher.dart';

class LocalDirectoryAccess {
  static const _channel = MethodChannel(
    'com.kodjodevf.mangayomi.local_directory_access',
  );

  static Future<String?> pickDirectory(BuildContext context) async {
    if (!Platform.isIOS) return null;
    try {
      return await _channel.invokeMethod<String>('pickDirectory');
    } on PlatformException catch (e, stack) {
      if (e.code == 'signed_as_other_app' && context.mounted) {
        final ids = (e.details as Map?) ?? const {};
        await _explainSigning(context, '${ids['signed']}', '${ids['bundle']}');
        return null;
      }
      toastError(
        e,
        stack: stack,
        source: 'folder picker',
        message: e.message ?? e.code,
      );
      return null;
    }
  }

  static Future<void> _explainSigning(
    BuildContext context,
    String signed,
    String bundle,
  ) async {
    final l10n = context.l10n;
    final show = await showShioriConfirm(
      context,
      title: l10n.folders_unavailable,
      message: l10n.folders_unavailable_why(signed, bundle),
      confirmLabel: l10n.show_in_files,
      cancelLabel: l10n.ok,
    );
    final own = show ? await getLocalLibrary() : null;
    if (own == null) return;
    await own.create(recursive: true);
    await launchUrl(Uri.parse('shareddocuments://${own.path}'));
  }

  static final notDownloaded = <String>{};

  static final unreachable = <String>{};

  static Future<List<LocalDirectoryEntry>?> listDirectory(String path) async {
    if (!Platform.isIOS) return null;
    final result = await _channel.invokeMethod<List<dynamic>>('listDirectory', {
      'path': path,
    });
    if (result == null) return null;
    // iCloud may list a downloading file twice, also as placeholder
    final byPath = <String, Map>{};
    for (final entry in result.whereType<Map>()) {
      final file = entry['path'] as String? ?? '';
      final seen = byPath[file];
      if (file.isNotEmpty && (seen == null || seen['downloaded'] == 'no')) {
        byPath[file] = entry;
      }
    }
    refreshNotDownloaded(notDownloaded, path, [
      for (final MapEntry(key: file, value: entry) in byPath.entries)
        if (entry['downloaded'] == 'no') file,
    ]);
    return [
      for (final MapEntry(key: file, value: entry) in byPath.entries)
        LocalDirectoryEntry(
          path: file,
          type: entry['type'] as String? ?? 'other',
        ),
    ];
  }

  static Future<String?> resolvedPath(String path) async {
    if (!Platform.isIOS) return null;
    try {
      return await _channel.invokeMethod<String>('resolvedPath', {
        'path': path,
      });
    } catch (_) {
      return null;
    }
  }

  static Future<void> release(String path) async {
    if (!Platform.isIOS) return;
    try {
      await _channel.invokeMethod<void>('releaseDirectory', {'path': path});
    } catch (_) {}
  }

  static Future<DownloadResult> download(String path) async {
    if (!Platform.isIOS) return DownloadResult.ready;
    try {
      final ok =
          await _channel
              .invokeMethod<bool>('ensureDownloaded', {'path': path})
              .timeout(const Duration(minutes: 1)) ??
          false;
      if (!ok) return DownloadResult.failed;
      notDownloaded.remove(path);
      return DownloadResult.ready;
    } on TimeoutException {
      // Otherwise the native wait keeps blocking a thread
      await cancelDownload(path);
      return DownloadResult.timedOut;
    } catch (_) {
      return DownloadResult.failed;
    }
  }

  static Future<bool> ensureDownloaded(String path) async =>
      await download(path) == DownloadResult.ready;

  static Future<void> cancelDownload(String path) async {
    if (!Platform.isIOS) return;
    try {
      await _channel.invokeMethod<void>('cancelDownload', {'path': path});
    } catch (_) {}
  }

  static Future<int?> fileSize(String path) async {
    if (!Platform.isIOS) return null;
    try {
      return await _channel.invokeMethod<int>('fileSize', {'path': path});
    } catch (_) {
      return null;
    }
  }
}

class LocalDirectoryEntry {
  final String path;
  final String type;

  const LocalDirectoryEntry({required this.path, required this.type});

  bool get isDirectory => type == 'directory';
  bool get isFile => type == 'file';
}
