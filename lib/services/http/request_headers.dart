import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/same_site.dart';

class MCookieManager extends InterceptorContract {
  MCookieManager(this.reqcopyWith, {this.useDefaultUserAgent = false});

  Map<String, dynamic>? reqcopyWith;
  final bool useDefaultUserAgent;

  @override
  Future<BaseRequest> interceptRequest({required BaseRequest request}) async {
    _ownCookie[request] = (request.headers[HttpHeaders.cookieHeader],);
    final settings = settingsRepository.currentOrNull;
    final cookie = MClient.getCookiesPref(
      request.url.toString(),
      cookiesList: settings?.cookiesList ?? const <MCookie>[],
    );
    applyStoredRequestHeaders(
      request,
      cookieHeaders: cookie,
      userAgent: settings?.userAgent ?? defaultUserAgent,
      earnedBy: MClient.cookieAgent(
        request.url.toString(),
        cookiesList: settings?.cookiesList ?? const <MCookie>[],
      ),
      useDefaultUserAgent: useDefaultUserAgent,
    );
    if (reqcopyWith?['useDartHttpClient'] != true) {
      applyDefaultUserAgent(request, plainUserAgent);
    }
    try {
      if (reqcopyWith != null) {
        if (reqcopyWith!["followRedirects"] != null) {
          request.followRedirects = reqcopyWith!["followRedirects"];
        }
        if (reqcopyWith!["maxRedirects"] != null) {
          request.maxRedirects = reqcopyWith!["maxRedirects"];
        }
        if (reqcopyWith!["contentLength"] != null) {
          request.contentLength = reqcopyWith!["contentLength"];
        }
        if (reqcopyWith!["persistentConnection"] != null) {
          request.persistentConnection = reqcopyWith!["persistentConnection"];
        }
      }
    } catch (_) {}
    return request;
  }

  @override
  Future<BaseResponse> interceptResponse({
    required BaseResponse response,
  }) async {
    return response;
  }
}

final _ownCookie = Expando<(String?,)>();

/// Sources must not see cookies the app added for other sites
Map<String, String> shownHeaders(BaseRequest request, {required String? site}) {
  final own = _ownCookie[request];
  final home = Uri.tryParse(site ?? '')?.host ?? '';
  if (own == null || sameSite(request.url.host, home)) return request.headers;
  return {
    for (final MapEntry(:key, :value) in request.headers.entries)
      if (key.toLowerCase() != HttpHeaders.cookieHeader)
        key: value
      else
        key: ?own.$1,
  };
}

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

@visibleForTesting
void applyDefaultUserAgent(BaseRequest request, String? userAgent) {
  if (hasUserAgentHeader(request.headers) || userAgent == null) return;

  final normalized = unquoteJsString(userAgent);
  if (normalized.isNotEmpty) {
    request.headers[HttpHeaders.userAgentHeader] = normalized;
  }
}

@visibleForTesting
bool hasUserAgentHeader(Map<String, String> headers) =>
    headers.keys.any((key) => key.toLowerCase() == HttpHeaders.userAgentHeader);

String agentFor(String? cookie, {required String? set, String? earnedBy}) {
  final typed = unquoteJsString(set ?? '');
  final earned = unquoteJsString(earnedBy ?? '');
  if (earned.isEmpty) return typed;
  return _checkPairs(cookie).isNotEmpty || typed == defaultUserAgent
      ? earned
      : typed;
}

@visibleForTesting
void applyStoredRequestHeaders(
  BaseRequest request, {
  required Map<String, String> cookieHeaders,
  required String? userAgent,
  required bool useDefaultUserAgent,
  String? earnedBy,
}) {
  final stored = cookieHeaders[HttpHeaders.cookieHeader];
  final agent = agentFor(stored, set: userAgent, earnedBy: earnedBy);
  if (stored != null) {
    final cookie = _mergeCookies(
      request.headers[HttpHeaders.cookieHeader],
      stored,
    );
    request.headers[HttpHeaders.cookieHeader] = cookie;
    // cf_clearance only works with the user agent that earned it
    final check = _checkPairs(stored);
    if (check.isNotEmpty &&
        _checkPairs(cookie).containsAll(check) &&
        agent.isNotEmpty) {
      request.headers.removeWhere(
        (key, _) => key.toLowerCase() == HttpHeaders.userAgentHeader,
      );
      request.headers[HttpHeaders.userAgentHeader] = agent;
      return;
    }
  }
  if (cookieHeaders.isNotEmpty || useDefaultUserAgent) {
    applyDefaultUserAgent(request, agent);
  }
}

String _mergeCookies(String? own, String stored) {
  if (own == null || own.trim().isEmpty) return stored;
  String name(String pair) => pair.split('=').first.trim();
  final names = own.split(';').map(name).toSet();
  return [
    own.trim().replaceFirst(RegExp(r'[;\s]+$'), ''),
    for (final pair in stored.split('; '))
      if (!names.contains(name(pair))) pair,
  ].join('; ');
}

final _checkCookie = RegExp(r'^(cf_clearance|_vcrcs|aws-waf-token|__ddg\w*)=');

Set<String> _checkPairs(String? cookieHeader) => {
  for (final pair in (cookieHeader ?? '').split(';'))
    if (_checkCookie.hasMatch(pair.trim())) pair.trim(),
};

String? clearanceIn(String? cookieHeader) {
  for (final pair in (cookieHeader ?? '').split(';')) {
    final i = pair.indexOf('=');
    if (i > 0 && pair.substring(0, i).trim() == 'cf_clearance') {
      return pair.substring(i + 1).trim();
    }
  }
  return null;
}
