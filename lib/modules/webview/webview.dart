import 'dart:async';
import 'dart:collection';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/modules/webview/in_app_browser.dart';
import 'package:mangayomi/modules/webview/linux_webview.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/providers/general_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/external_browser.dart';
import 'package:mangayomi/services/http/site_cookies.dart';
import 'package:mangayomi/services/http/webview_server.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:share_plus/share_plus.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/share.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/utils/web_view.dart';

class MangaWebView extends ConsumerStatefulWidget {
  final String url;
  final String title;

  final bool check;

  final String? take;
  const MangaWebView({
    super.key,
    required this.url,
    required this.title,
    this.check = false,
    this.take,
  });

  @override
  ConsumerState<MangaWebView> createState() => _MangaWebViewState();
}

class _MangaWebViewState extends ConsumerState<MangaWebView> {
  MyInAppBrowser? browser;
  double _progress = 0;
  bool isNotWebviewWindow = false;
  bool _initialized = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    if (isWindows && !hasWebView) {
      unawaited(ExternalBrowser.open(widget.url));
      WidgetsBinding.instance.addPostFrameCallback((_) => _popWebviewRoute());
    } else if (isLinux || isWindows) {
      _runWebViewDesktop();
    } else {
      setState(() {
        isNotWebviewWindow = true;
      });
    }
  }

  @override
  void dispose() {
    // Also close the window and cookie poll on router and back pops
    if (isLinux) {
      _linux.close();
    } else {
      _closeBrowser();
    }
    super.dispose();
  }

  String? _script(String send) => widget.take == null
      ? null
      : '(() => { const give = (value) => { $send };\n${widget.take} })();';

  late final _scripts = UnmodifiableListView([
    if (_script("window.flutter_inappwebview.callHandler('give', value)")
        case final script?)
      UserScript(
        source: script,
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
      ),
  ]);

  void _control(InAppWebViewController controller) {
    _webViewController = controller;
    if (widget.take == null) return;
    controller.addJavaScriptHandler(
      handlerName: 'give',
      callback: (said) => _given('${said.first}'),
    );
  }

  void _given(String value) {
    if (isLinux) {
      _linux.close();
    } else {
      _closeBrowser();
    }
    _popWebviewRoute(value);
  }

  bool _browserClosed = false;

  /// Disposing twice throws
  void _closeBrowser() {
    if (_browserClosed) return;
    _browserClosed = true;
    if (browser != null && browser!.isOpened()) {
      browser!.close();
    }
    browser?.dispose();
  }

  late final _linux = LinuxWebView(
    onNavigation: (state) {
      if (!mounted) return;
      setState(() {
        _progress = state.isLoading ? 0 : 1;
        _canGoback = state.canGoBack;
        _canGoForward = state.canGoForward;
      });
    },
    onUrl: (url) {
      if (mounted && url != _url) setState(() => _url = url);
    },
    onClosed: _popWebviewRoute,
    onGiven: _given,
  );
  bool _routePopped = false;

  void _popWebviewRoute([Object? result]) {
    if (_routePopped) return;
    _routePopped = true;
    if (mounted) {
      Navigator.pop(context, result);
    }
  }

  Future<void> _keepSignIn() async {
    try {
      if (_webViewController case final controller?) {
        await keepSignIn(controller, _url).timeout(const Duration(seconds: 2));
      }
    } catch (_) {}
  }

  Future<void> _closeOncePassed() async {
    if (!widget.check || _routePopped || await siteStillAsks(widget.url)) {
      return;
    }
    if (isWindows) _closeBrowser();
    _popWebviewRoute(true);
  }

  Future<void> _runWebViewDesktop() async {
    String? ua = ref.watch(userAgentStateProvider);
    if (ua == defaultUserAgent) {
      ua = null;
    }
    if (isLinux) {
      await _linux.open(
        widget.url,
        title: widget.title,
        size: MediaQuery.sizeOf(context),
        script: _script('window.given = value'),
      );
    } else {
      browser = MyInAppBrowser(
        scripts: _scripts,
        controller: _control,
        onProgress: (progress) async {
          final canGoback = await _webViewController?.canGoBack();
          final canGoForward = await _webViewController?.canGoForward();
          final title = await _webViewController?.getTitle();
          final url = await _webViewController?.getUrl();
          if (mounted) {
            setState(() {
              _progress = progress / 100;
              _url = url.toString();
              _title = title ?? _title;
              _canGoback = canGoback ?? false;
              _canGoForward = canGoForward ?? false;
            });
          }
        },
        onExitCallback: () {
          _browserClosed = true;
          _popWebviewRoute();
        },
        onLoaded: _closeOncePassed,
      );
      await browser!.openUrlRequest(
        urlRequest: URLRequest(url: WebUri(widget.url)),
        settings: InAppBrowserClassSettings(
          browserSettings: InAppBrowserSettings(
            presentationStyle: ModalPresentationStyle.POPOVER,
          ),
          webViewSettings: InAppWebViewSettings(
            isInspectable: kDebugMode,
            useShouldOverrideUrlLoading: true,
            userAgent: ua,
          ),
        ),
      );
    }
  }

  InAppWebViewController? _webViewController;
  late String _url = widget.url;
  late String _title = widget.title;
  bool _canGoback = false;
  bool _canGoForward = false;

  String? _failure;
  bool _opened = false;

  void _reload() {
    if (isLinux) {
      _linux.reload();
    } else if (_opened) {
      _webViewController?.reload();
    } else {
      _webViewController?.loadUrl(urlRequest: URLRequest(url: WebUri(_url)));
    }
  }

  final _ends = PageEnds();

  void _pageGone() {
    if (!mounted) return;
    if (_ends.tryAgain()) return _reload();
    setState(() {
      _opened = false;
      _failure = l10nLocalizations(context)!.cannot_open_title;
      _progress = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = l10nLocalizations(context);
    return Material(
      child: SafeArea(
        child: PopScope(
          canPop: !_canGoback,
          onPopInvokedWithResult: (didPop, result) async {
            if (didPop) return _keepSignIn();
            final canGoback = await _webViewController?.canGoBack();
            if (canGoback ?? false) {
              unawaited(_webViewController?.goBack());
            } else if (context.mounted) {
              context.pop();
            }
          },
          child: Column(
            children: [
              SizedBox(
                height: AppBar().preferredSize.height,
                child: Row(
                  children: [
                    Expanded(
                      child: ListTile(
                        dense: true,
                        subtitle: Text(
                          _url,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.shiori.caption,
                        ),
                        title: Text(
                          _title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.shiori.text.row.copyWith(
                            color: context.shiori.color.fg,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        leading: IconButton(
                          tooltip: MaterialLocalizations.of(context)
                              .closeButtonTooltip,
                          onPressed: () async {
                            if (isLinux) {
                              _linux.close();
                              _popWebviewRoute();
                              return;
                            }
                            if (isWindows) {
                              await _keepSignIn();
                              _closeBrowser();
                            }
                            _popWebviewRoute();
                          },
                          icon: const Icon(Symbols.close_rounded, fill: 1),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: MaterialLocalizations.of(context)
                          .backButtonTooltip,
                      icon: Icon(
                        Symbols.arrow_back_rounded,
                        fill: 1,
                        color: _canGoback
                            ? null
                            : context.shiori.color.fg.withValues(
                                alpha: Alphas.disabled,
                              ),
                      ),
                      onPressed: _canGoback
                          ? () {
                              if (isLinux) {
                                _linux.back();
                              } else {
                                _webViewController?.goBack();
                              }
                            }
                          : null,
                    ),
                    IconButton(
                      tooltip: context.l10n.go_forward,
                      icon: Icon(
                        Symbols.arrow_forward_rounded,
                        fill: 1,
                        color: _canGoForward
                            ? null
                            : context.shiori.color.fg.withValues(
                                alpha: Alphas.disabled,
                              ),
                      ),
                      onPressed: _canGoForward
                          ? () {
                              if (isLinux) {
                                _linux.forward();
                              } else {
                                _webViewController?.goForward();
                              }
                            }
                          : null,
                    ),
                    ShioriMenuButton(
                      tooltip: MaterialLocalizations.of(context)
                          .moreButtonTooltip,
                      items: [
                        ShioriMenuItem(
                          label: l10n!.refresh,
                          icon: Symbols.refresh_rounded,
                          onSelected: _reload,
                        ),
                        ShioriMenuItem(
                          label: l10n.share,
                          icon: Symbols.share_rounded,
                          onSelected: () {
                            final box =
                                context.findRenderObject() as RenderBox?;
                            shareOrCopy(
                              ShareParams(
                                text: _url,
                                sharePositionOrigin:
                                    box!.localToGlobal(Offset.zero) & box.size,
                              ),
                            );
                          },
                        ),
                        ShioriMenuItem(
                          label: l10n.open_in_browser,
                          icon: Symbols.open_in_browser_rounded,
                          // flutter_inappwebview has no Linux support
                          onSelected: () => isLinux
                              ? ExternalBrowser.open(_url)
                              : InAppBrowser.openWithSystemBrowser(
                                  url: WebUri(_url),
                                ),
                        ),
                        null,
                        ShioriMenuItem(
                          label: l10n.clear_cookie,
                          icon: Symbols.cookie_rounded,
                          destructive: true,
                          onSelected: () async {
                            if (isLinux) {
                              await WebviewWindow.clearAll();
                            }
                            await SiteCookies.forget(_url);
                            botToast(l10n.cookies_deleted);
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              _progress < 1.0
                  ? ShioriProgressBar(
                      value: isLinux ? null : _progress,
                      height: 2,
                    )
                  : Container(),
              if (isNotWebviewWindow)
                Expanded(
                  // A TV remote needs the WebView focused
                  child: Stack(
                    children: [
                      Focus(
                        autofocus: isTv,
                        child: InAppWebView(
                          webViewEnvironment: webViewEnvironment,
                          initialUserScripts: _scripts,
                          onWebViewCreated: _control,
                          onLoadStart: (controller, url) async {
                            if (mounted) {
                              setState(() {
                                _url = url.toString();
                                _failure = null;
                              });
                            }
                          },
                          onReceivedError: (controller, request, error) {
                            if (_opened ||
                                !mounted ||
                                request.isForMainFrame == false ||
                                error.type == WebResourceErrorType.CANCELLED) {
                              return;
                            }
                            setState(() {
                              _failure = error.description;
                              _progress = 1;
                            });
                          },
                          shouldOverrideUrlLoading: (
                            controller,
                            navigationAction,
                          ) => navigationPolicy(navigationAction),
                          onPageCommitVisible: (_, _) => _opened = true,
                          onWebContentProcessDidTerminate: (_) => _pageGone(),
                          onRenderProcessGone: (_, _) => _pageGone(),
                          onLoadStop: (controller, url) async {
                            await keepSignIn(controller, url.toString());
                            unawaited(_closeOncePassed());
                            if (mounted) {
                              setState(() {
                                _url = url.toString();
                              });
                            }
                          },
                          onProgressChanged: (controller, progress) async {
                            if (mounted) {
                              setState(() {
                                _progress = progress / 100;
                              });
                            }
                          },
                          onUpdateVisitedHistory:
                              (controller, url, isReload) async {
                                final canGoback = await controller.canGoBack();
                                final canGoForward = await controller
                                    .canGoForward();
                                final title = await controller.getTitle();
                                if (mounted) {
                                  setState(() {
                                    _url = url.toString();
                                    _title = title ?? _title;
                                    _canGoback = canGoback;
                                    _canGoForward = canGoForward;
                                  });
                                }
                              },
                          initialUrlRequest: URLRequest(
                            url: WebUri(widget.url),
                          ),
                        ),
                      ),
                      if (_failure case final failure?)
                        Positioned.fill(
                          child: ColoredBox(
                            color: context.shiori.color.ink0,
                            child: ErrorState(
                              detail: failure,
                              onRetry: _reload,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
