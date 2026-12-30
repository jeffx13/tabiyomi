import 'dart:io';

import 'package:mangayomi/services/remote_webview/remote_webview_host.dart';

int cfPort = 0;

String webviewBridgeToken = '';

Map<String, String> get webviewServerHeaders => {
  HttpHeaders.contentTypeHeader: 'application/json',
  RemoteWebViewHost.tokenHeader: webviewBridgeToken,
};
