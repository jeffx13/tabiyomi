import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:path_provider/path_provider.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

@immutable
class WindowGeometry {
  const WindowGeometry({
    required this.size,
    this.position,
    this.isMaximized = false,
  });

  final Size size;
  final Offset? position;
  final bool isMaximized;

  static const minimumSide = 100.0;

  static WindowGeometry? fromJson(Object? json) {
    if (json is! Map) return null;
    final width = json['width'];
    final height = json['height'];
    if (width is! num || height is! num) return null;
    if (width < minimumSide || height < minimumSide) return null;
    final x = json['x'];
    final y = json['y'];
    return WindowGeometry(
      size: Size(width.toDouble(), height.toDouble()),
      position: x is num && y is num
          ? Offset(x.toDouble(), y.toDouble())
          : null,
      isMaximized: json['isMaximized'] == true,
    );
  }

  Map<String, Object?> toJson() => {
    'width': size.width,
    'height': size.height,
    'x': position?.dx,
    'y': position?.dy,
    'isMaximized': isMaximized,
  };

  /// A tiling compositor takes a screen-sized window for fullscreen
  bool coversAScreen(Iterable<Size> screens) => screens.any(
    (screen) => size.width >= screen.width && size.height >= screen.height,
  );

  bool isOnADisplay(Iterable<Rect> displays) {
    final at = position;
    if (at == null || displays.isEmpty) return true;
    final window = at & size;
    return displays.any((display) {
      final shared = window.intersect(display);
      return shared.width >= minimumSide && shared.height >= minimumSide;
    });
  }

  @override
  bool operator ==(Object other) =>
      other is WindowGeometry &&
      other.size == size &&
      other.position == position &&
      other.isMaximized == isMaximized;

  @override
  int get hashCode => Object.hash(size, position, isMaximized);

  @override
  String toString() => 'WindowGeometry(${toJson()})';
}

class WindowGeometryStore {
  WindowGeometryStore._();

  static const _fileName = 'window_geometry.json';

  /// Linux reports every step of a resize or move
  static const settleDelay = Duration(milliseconds: 500);

  static Timer? _pending;

  @visibleForTesting
  static Future<File> Function() file = () async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}/$_fileName');
  };

  @visibleForTesting
  static Iterable<Size> Function() screens = () => PlatformDispatcher
      .instance
      .displays
      .map((display) => display.size / display.devicePixelRatio);

  @visibleForTesting
  static Future<Iterable<Rect>> Function() displays = () async {
    try {
      return [
        for (final display in await screenRetriever.getAllDisplays())
          if (display.visiblePosition != null && display.visibleSize != null)
            display.visiblePosition! & display.visibleSize!,
      ];
    } catch (error, stack) {
      recordError(error, stack: stack, source: 'window_geometry');
      return const [];
    }
  };

  static Future<WindowGeometry?> read() async {
    final saved = await file();
    if (!await saved.exists()) return null;
    try {
      return WindowGeometry.fromJson(jsonDecode(await saved.readAsString()));
    } on FormatException catch (error, stack) {
      recordError(
        error,
        stack: stack,
        source: 'window_geometry',
        level: LogLevel.warning,
      );
      return null;
    }
  }

  static Future<void> restore() async {
    try {
      final geometry = await read();
      if (geometry == null) return;
      if (geometry.coversAScreen(screens())) {
        if (geometry.isMaximized) await windowManager.maximize();
        return;
      }
      await windowManager.setSize(geometry.size);
      final position = geometry.position;
      if (position != null && geometry.isOnADisplay(await displays())) {
        await windowManager.setPosition(position);
      }
      if (geometry.isMaximized) await windowManager.maximize();
    } catch (error, stack) {
      recordError(error, stack: stack, source: 'window_geometry');
    }
  }

  static void scheduleSave() {
    _pending?.cancel();
    _pending = Timer(settleDelay, () => unawaited(save()));
  }

  static Future<void> save() async {
    _pending?.cancel();
    _pending = null;
    try {
      if (await windowManager.isFullScreen()) return;
      if (await windowManager.isMinimized()) return;
      final bounds = await windowManager.getBounds();
      var geometry = WindowGeometry(
        size: bounds.size,
        position: bounds.topLeft,
      );
      if (await windowManager.isMaximized()) {
        final previous = await read();
        geometry = WindowGeometry(
          size: previous?.size ?? geometry.size,
          position: previous?.position ?? geometry.position,
          isMaximized: true,
        );
      }
      await _write(geometry);
    } catch (error, stack) {
      recordError(error, stack: stack, source: 'window_geometry');
    }
  }

  static Future<void> _lastWrite = Future.value();

  static Future<void> _write(WindowGeometry geometry) {
    final run = _lastWrite.then((_) => _writeNow(geometry));
    _lastWrite = run.then((_) {}, onError: (_) {});
    return run;
  }

  static Future<void> _writeNow(WindowGeometry geometry) async {
    final saved = await file();
    await saved.parent.create(recursive: true);
    final next = File('${saved.path}.tmp');
    await next.writeAsString(jsonEncode(geometry.toJson()), flush: true);
    await next.rename(saved.path);
  }
}
