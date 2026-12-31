import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mangayomi/eval/source_deadline.dart';
import 'package:mangayomi/services/http/webview_address.dart';

Future<String> evaluateInWebview(
  String url,
  Map<String, String> headers,
  List<dynamic> scripts, {
  num? seconds,
}) async {
  try {
    final answer = await http.post(
      Uri.parse('http://localhost:$cfPort/evaluateJavascriptViaWebview'),
      headers: webviewServerHeaders,
      body: jsonEncode({
        'url': url,
        'headers': headers,
        'scripts': scripts,
        'time': seconds ?? 30,
      }),
    );
    if (answer.statusCode != 200) return '';
    return (jsonDecode(answer.body) as Map)['result']?.toString() ?? '';
  } finally {
    sourceAnswered();
  }
}
