import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:mangayomi/eval/aidoku/log.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/response_url.dart';
import 'package:mangayomi/src/rust/aidoku_wasm/host_net.dart';

const _maxResponseBytes = 128 * 1024 * 1024;

Future<AidokuNetResponse> answerAidokuRequest(
  Source source,
  AidokuNetRequest req,
) async {
  try {
    http.Client client;
    try {
      client = MClient.init();
    } catch (_) {
      client = http.Client();
    }
    final uri = Uri.parse(req.url);
    final request = http.Request(req.method.toUpperCase(), uri);
    for (final (k, v) in req.headers) {
      request.headers[k] = v;
    }
    if (req.body != null && req.body!.isNotEmpty) {
      request.bodyBytes = req.body!;
    }
    final timeout = req.timeoutMs > 0
        ? Duration(milliseconds: req.timeoutMs)
        : const Duration(seconds: 60);
    var abandoned = false;
    final (
      streamed,
      body,
    ) = await () async {
      final streamed = await client.send(request);
      final chunks = BytesBuilder(copy: false);
      await for (final chunk in streamed.stream) {
        if (abandoned) break;
        if (chunks.length + chunk.length > _maxResponseBytes) {
          throw StateError('response is larger than $_maxResponseBytes bytes');
        }
        chunks.add(chunk);
      }
      return (streamed, chunks.takeBytes());
    }().timeout(
      timeout,
      onTimeout: () {
        abandoned = true;
        throw TimeoutException('no complete response in $timeout', timeout);
      },
    );
    return AidokuNetResponse(
      statusCode: streamed.statusCode,
      url: responseUrl(streamed).toString(),
      headers: [
        for (final MapEntry(:key, :value) in streamed.headers.entries)
          (key, value),
      ],
      body: body,
    );
  } catch (e, st) {
    AidokuLog.error(
      'AidokuService:HTTP',
      'Error fetching ${req.url}: $e',
      e,
      st,
    );
    return AidokuNetResponse(
      statusCode: 0,
      url: req.url,
      headers: const [],
      body: Uint8List(0),
      error: e.toString(),
    );
  }
}
