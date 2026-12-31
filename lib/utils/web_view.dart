import 'dart:async';
import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show WebViewEnvironment;
import 'package:mangayomi/utils/platform_utils.dart';

WebViewEnvironment? webViewEnvironment;

bool get hasWebView => isMobile || isApple || webViewEnvironment != null;

/// Windows crashes if you answer after the web view is gone
Future<T> answerWhile<T>(bool Function() open, Future<T> answer) async {
  final said = await answer;
  return open() ? said : Completer<T>().future;
}

class PageEnds {
  final _times = <DateTime>[];

  /// A page too big for memory would reload forever
  bool tryAgain() {
    final now = DateTime.now();
    _times
      ..removeWhere((t) => now.difference(t) > const Duration(minutes: 1))
      ..add(now);
    return _times.length < 3;
  }

  void clear() => _times.clear();
}

/// Linux WebViews report strings as JSON, quotes included.
String unquoteJsString(String text) {
  final value = text.trim();
  if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is String) return decoded.trim();
    } catch (_) {}
  }
  return value;
}
