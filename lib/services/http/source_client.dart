import 'dart:async';
import 'dart:io';

import 'package:http/http.dart';
import 'package:mangayomi/services/http/cloudflare_challenge.dart';
import 'package:mangayomi/services/http/request_headers.dart';
import 'package:mangayomi/services/http/response_url.dart';
import 'package:mangayomi/services/http/source_answers.dart';

class SourceClient extends BaseClient {
  SourceClient(
    this._inner, {
    this.options,
    this.passesChecks = true,
    this.useDefaultUserAgent = false,
  });

  final Client _inner;

  final Map<String, dynamic>? options;

  final bool passesChecks;

  final bool useDefaultUserAgent;

  static const _mostChecks = 2;

  @override
  Future<StreamedResponse> send(BaseRequest request) async {
    // The body can only be read once but is sent again after a check
    final body = await request.finalize().toBytes();
    for (var checks = 0; ; checks++) {
      final asked =
          AbortableRequest(
              request.method,
              request.url,
              abortTrigger: request is Abortable ? request.abortTrigger : null,
            )
            ..headers.addAll(request.headers)
            ..followRedirects = request.followRedirects
            ..maxRedirects = request.maxRedirects
            ..persistentConnection = request.persistentConnection
            ..bodyBytes = body;
      dressRequest(
        asked,
        options: options,
        useDefaultUserAgent: useDefaultUserAgent,
      );
      logRequest(asked);
      final (answer, page) = await _withPage(await _inner.send(asked));
      if (passesChecks &&
          checks < _mostChecks &&
          isSiteCheck(page ?? answer) &&
          await passSiteCheck(asked, page ?? answer)) {
        unawaited(answer.stream.listen((_) {}).cancel());
        continue;
      }
      hearResponse(page ?? answer, alert: passesChecks);
      return answer;
    }
  }

  Future<(StreamedResponse, Response?)> _withPage(
    StreamedResponse answer,
  ) async {
    if (answer.statusCode != HttpStatus.forbidden ||
        !(answer.headers['server'] ?? '').toLowerCase().contains(
          'ddos-guard',
        )) {
      return (answer, null);
    }
    final page = await Response.fromStream(answer);
    return (_Read(page, url: responseUrl(answer)), page);
  }

  @override
  void close() => _inner.close();
}

class _Read extends StreamedResponse implements BaseResponseWithUrl {
  _Read(Response page, {required this.url})
    : super(
        ByteStream.fromBytes(page.bodyBytes),
        page.statusCode,
        contentLength: page.contentLength,
        request: page.request,
        headers: page.headers,
        isRedirect: page.isRedirect,
        persistentConnection: page.persistentConnection,
        reasonPhrase: page.reasonPhrase,
      );

  @override
  final Uri url;
}
