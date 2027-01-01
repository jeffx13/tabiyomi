import 'dart:convert';
import 'dart:io';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:http/http.dart';
import 'package:mangayomi/eval/http_response_extensions.dart';
import 'package:mangayomi/eval/source_deadline.dart';
import 'package:mangayomi/services/http/m_client.dart';

class JsHttpClient {
  late JavascriptRuntime runtime;

  final String? site;
  JsHttpClient(this.runtime, {this.site});

  void init() {
    // Building a client reads settings, too slow per request
    final clientCache = <String, Client>{};
    Client client(dynamic reqcopyWith) {
      final map = (reqcopyWith as Map?)?.toMapStringDynamic;
      return clientCache.putIfAbsent(
        jsonEncode(map ?? const <String, dynamic>{}),
        // Linux source catalogue requests otherwise carry no browser identity.
        // Keep other platforms unchanged and preserve any explicit source UA.
        () => MClient.init(
          reqcopyWith: map,
          useDefaultUserAgent: Platform.isLinux,
        ),
      );
    }

    for (final method in ['head', 'get', 'post', 'put', 'delete', 'patch']) {
      runtime.onMessage(
        'http_$method',
        (dynamic args) =>
            _toHttpResponse(client(args[1]), method.toUpperCase(), args, site),
      );
    }

    runtime.onMessage(
      'http_bytes',
      (dynamic args) =>
          _toBytes(client(null), args).whenComplete(sourceAnswered),
    );
    runtime.evaluate('''
class Client {
    constructor(reqcopyWith) {
        this.reqcopyWith = reqcopyWith;
    }
}
for (const method of ["head", "get", "post", "put", "delete", "patch"]) {
    const takesBody = method !== "head" && method !== "get";
    Client.prototype[method] = async function (url, headers, body) {
        const result = await sendMessage(
            "http_" + method,
            JSON.stringify([null, this.reqcopyWith, url, headers, takesBody ? body : null])
        );
        return JSON.parse(result);
    };
}
async function requestBytes(method, url, headers = {}, body = null) {
    const result = await sendMessage(
        "http_bytes",
        JSON.stringify([method, url, headers, body])
    );
    return JSON.parse(result);
}
''');
  }
}

Future<String> _toHttpResponse(
  Client client,
  String method,
  List args,
  String? site,
) {
  final body = switch (args[4]) {
    final Map map => map.toMapStringDynamic,
    final body => body,
  };
  return sendBridgeRequest(
    client,
    method,
    args[2] as String,
    (args[3] as Map?)?.toMapStringString ?? {},
    body,
    site: site,
  ).whenComplete(sourceAnswered);
}

Future<String> _toBytes(Client client, List args) async {
  final response = await bridgeResponse(
    client,
    (args[0] as String).toUpperCase(),
    args[1] as String,
    (args[2] as Map?)?.toMapStringString ?? {},
    args[3],
  );
  return jsonEncode({
    'statusCode': response.statusCode,
    'headers': response.headers,
    'body': latin1.decode(response.bodyBytes),
  });
}
