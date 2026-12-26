import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/eval/source_deadline.dart';
import 'package:mangayomi/services/http/cf_proxy_store.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/log/log.dart';
import 'package:mangayomi/utils/toast.dart';

const _redactedHeaders = {
  'authorization',
  'proxy-authorization',
  'cookie',
  'set-cookie',
  'x-api-key',
  'simkl-api-key',
  'trakt-api-key',
};

/// Users share the log file, never write tokens or cookies to it
@visibleForTesting
Map<String, String> redactHeaders(Map<String, String> headers) => {
  for (final MapEntry(:key, :value) in headers.entries)
    key: _redactedHeaders.contains(key.toLowerCase()) ? '<redacted>' : value,
};

class LoggerInterceptor extends InterceptorContract {
  LoggerInterceptor(this.showCloudFlareError);
  bool showCloudFlareError;
  @override
  Future<BaseRequest> interceptRequest({required BaseRequest request}) async {
    final head = "----- Request -----\n${request.toString()}\nheaders: ";

    if (kDebugMode || useLogger) {
      // ignore: avoid_print
      print("$head${request.headers}");
      Logger.add(LoggerLevel.info, "$head${redactHeaders(request.headers)}");
    }

    return request;
  }

  @override
  Future<BaseResponse> interceptResponse({
    required BaseResponse response,
  }) async {
    final answer = answerOf(response, alert: showCloudFlareError);
    if (showCloudFlareError && (kDebugMode || useLogger)) {
      final content =
          "----- Response -----\n${response.request?.method}: ${answer.url}, statusCode: ${answer.status} ${answer.challenged ? "The site asks for a person" : ""}";
      // ignore: avoid_print
      print(content);
      Logger.add(LoggerLevel.info, content);
    }
    hearAnswer(answer);
    sourceAnswered();
    return response;
  }
}

typedef SourceAnswer = ({String url, int status, bool challenged, bool alert});

SourceAnswer answerOf(BaseResponse response, {required bool alert}) => (
  url: '${response.request?.url}',
  status: response.statusCode,
  challenged: isSiteCheck(response),
  alert: alert,
);

final _tellKey = Object();

Future<T> tellingAnswers<T>(
  void Function(SourceAnswer answer) tell,
  Future<T> Function() body,
) => runZoned(body, zoneValues: {_tellKey: tell});

void hearAnswer(SourceAnswer answer) {
  final tell = Zone.current[_tellKey] as void Function(SourceAnswer)?;
  if (tell != null) return tell(answer);
  final log = SourceRequestLog._current;
  log?._heard(answer);
  if (!answer.alert || !answer.challenged || (log?.quiet ?? false)) return;
  final scope = Zone.current[_checkScopeKey] as SiteCheckScope?;
  scope == null ? _tellOfCheck(answer) : scope._last = answer;
}

final _requestLogKey = Object();

class SourceRequestLog {
  SourceRequestLog({this.quiet = false});

  final bool quiet;

  int? status;

  String? check;

  static SourceRequestLog? get _current =>
      Zone.current[_requestLogKey] as SourceRequestLog?;

  Future<T> run<T>(Future<T> Function() body) =>
      runZoned(body, zoneValues: {_requestLogKey: this});

  void _heard(SourceAnswer answer) {
    check = answer.challenged ? answer.url : null;
    status = answer.status >= 400 ? answer.status : null;
  }
}

final _checkScopeKey = Object();

class SiteCheckScope {
  SiteCheckScope({void Function(SourceAnswer)? onShow})
    : _onShow = onShow ?? _tellOfCheck;

  final void Function(SourceAnswer) _onShow;
  SourceAnswer? _last;

  Future<T> run<T>(
    Future<T> Function() operation, {
    required bool Function(T result) hasUsableResult,
  }) async {
    _last = null;
    try {
      final result = await runZoned(
        operation,
        zoneValues: {_checkScopeKey: this},
      );
      _complete(hasUsableResult: hasUsableResult(result));
      return result;
    } catch (_) {
      _complete(hasUsableResult: false);
      rethrow;
    }
  }

  void _complete({required bool hasUsableResult}) {
    final answer = _last;
    _last = null;
    if (answer != null && !hasUsableResult) _onShow(answer);
  }
}

void _tellOfCheck(SourceAnswer answer) {
  if (hasWebView) return siteChecks.met(answer.url);
  botToast(
    localizedMessage(
      (l10n) => CfProxyStore.url.trim().isEmpty
          ? l10n.cloudflare_add_bypass_url
          : l10n.site_check_title(siteOf(answer.url)),
    ),
  );
}

/// server: cloudflare alone is not a challenge, cf-mitigated is
bool isSiteCheck(BaseResponse response) {
  final headers = {
    for (final MapEntry(:key, :value) in response.headers.entries)
      key.trim().toLowerCase(): value.trim().toLowerCase(),
  };
  if (headers['cf-mitigated'] case final said?) return said == 'challenge';
  return headers['x-vercel-mitigated'] == 'challenge' ||
      const {'challenge', 'captcha'}.contains(headers['x-amzn-waf-action']) ||
      response.statusCode == HttpStatus.forbidden &&
          response is Response &&
          (headers['server'] ?? '').contains('ddos-guard') &&
          latin1
              .decode(response.bodyBytes)
              .toLowerCase()
              .contains('/ddos-guard/');
}
