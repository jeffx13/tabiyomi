import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show WebViewEnvironment;
import 'package:mangayomi/utils/platform_utils.dart';

WebViewEnvironment? webViewEnvironment;

bool get hasWebView => isMobile || isApple || webViewEnvironment != null;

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
