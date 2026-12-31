import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:mangayomi/modules/book_reader/book_links.dart';
import 'package:mangayomi/modules/book_reader/book_load.dart';
import 'package:mangayomi/modules/book_reader/book_page.dart';
import 'package:mangayomi/modules/book_reader/book_server.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/web_view.dart';
import 'package:url_launcher/url_launcher.dart';

class BookWebView extends StatelessWidget {
  const BookWebView({
    super.key,
    required this.server,
    required this.web,
    required this.page,
    required this.load,
    required this.onMessage,
  });

  final BookServer server;
  final bool web;
  final BookPage page;
  final BookLoad load;
  final Future<Object?> Function(List<dynamic> args) onMessage;

  @override
  Widget build(BuildContext context) => isIOS
      ? Stack(
          fit: StackFit.expand,
          children: [_view(context), _MenuFingers(page)],
        )
      : _view(context);

  Widget _view(BuildContext context) => InAppWebView(
    webViewEnvironment: webViewEnvironment,
    initialUrlRequest: URLRequest(url: server.page(web: web)),
    initialSettings: InAppWebViewSettings(
      isInspectable: kDebugMode,
      transparentBackground: true,
      disableContextMenu: true,
      supportZoom: false,
      builtInZoomControls: false,
      textZoom: 100,
      verticalScrollBarEnabled: false,
      horizontalScrollBarEnabled: false,
      disallowOverScroll: true,
      allowsLinkPreview: false,
      allowsBackForwardNavigationGestures: false,
      useShouldOverrideUrlLoading: true,
      mediaPlaybackRequiresUserGesture: true,
    ),
    contextMenu: ContextMenu(
      settings: ContextMenuSettings(hideDefaultSystemContextMenuItems: true),
    ),
    onWebViewCreated: (controller) {
      page.web = controller;
      load.awaitReady();
      controller.addJavaScriptHandler(
        handlerName: 'reader',
        callback: (args) => answerWhile(() => context.mounted, onMessage(args)),
      );
    },
    onProgressChanged: (controller, progress) {
      if (load.waiting) load.awaitReady();
    },
    shouldOverrideUrlLoading: (controller, action) async {
      final url = action.request.url?.toString() ?? '';
      final ours = server.page(web: web);
      if (url.startsWith('${ours.scheme}://${ours.host}:${ours.port}/') ||
          url.startsWith('blob:') ||
          url.startsWith('about:') ||
          url.startsWith('data:')) {
        return NavigationActionPolicy.ALLOW;
      }
      final uri = Uri.tryParse(url);
      if (uri != null && action.isForMainFrame && opensOutsideApp(uri)) {
        unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
      }
      return NavigationActionPolicy.CANCEL;
    },
    onConsoleMessage: (controller, message) {
      if (message.messageLevel == ConsoleMessageLevel.ERROR) {
        AppLogger.log(
          'book reader page: ${message.message}',
          logLevel: LogLevel.warning,
        );
      }
    },
    onReceivedError: (controller, request, error) {
      if (request.isForMainFrame ?? true) load.loadFailed(error.description);
    },
    onReceivedHttpError: (controller, request, response) {
      if (request.isForMainFrame ?? true) {
        load.loadFailed('HTTP ${response.statusCode}');
      }
    },
    onWebContentProcessDidTerminate: load.pageGone,
    onRenderProcessGone: (controller, detail) => load.pageGone(controller),
  );
}

/// iOS selection handles take nearby touches and break the next long press
class _MenuFingers extends StatefulWidget {
  const _MenuFingers(this.page);

  final BookPage page;

  @override
  State<_MenuFingers> createState() => _MenuFingersState();
}

class _MenuFingersState extends State<_MenuFingers> {
  int? _finger;

  void _tell(String does, PointerEvent e) {
    if (e.pointer != _finger) return;
    final at = (context.findRenderObject()! as RenderBox).globalToLocal(
      e.position,
    );
    unawaited(widget.page.call('menuFinger', [does, at.dx, at.dy]));
  }

  void _ended(String does, PointerEvent e) {
    _tell(does, e);
    if (e.pointer == _finger) _finger = null;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.page.menuAt,
    builder: (context, at, _) => Stack(
      children: [
        if (at != null)
          Positioned.fromRect(
            rect: at,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) {
                _finger ??= e.pointer;
                _tell('down', e);
              },
              onPointerMove: (e) => _tell('moved', e),
              onPointerUp: (e) => _ended('lifted', e),
              onPointerCancel: (e) => _ended('cancelled', e),
            ),
          ),
      ],
    ),
  );
}
