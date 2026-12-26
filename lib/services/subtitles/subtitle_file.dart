import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' show Client;
import 'package:mangayomi/services/download_manager/download_retry.dart';
import 'package:mangayomi/services/http/part_headers.dart';

Future<List<int>> fetchSubtitle(
  String named,
  Client client, {
  required String video,
  Map<String, String>? headers,
}) async {
  if (named.contains('\n')) return utf8.encode(named);
  final uri = Uri.tryParse(named.trim());
  if (uri == null || !uri.isScheme('http') && !uri.isScheme('https')) {
    return File(uri != null && uri.isScheme('file') ? uri.toFilePath() : named)
        .readAsBytes();
  }
  final asked = partHeaders(
    headers ?? const {},
    uri,
    video: Uri.tryParse(video) ?? Uri(),
  );
  // Drop the video's Range header, or the subtitle comes back cut
  asked.removeWhere((name, _) => name.toLowerCase() == HttpHeaders.rangeHeader);
  final response = await withRetry(
    () => client.get(uri, headers: asked),
    3,
    (_, error) => error,
    timeout: const Duration(seconds: 30),
  );
  if (response.statusCode != 200) {
    throw HttpException('subtitle ${response.statusCode}', uri: uri);
  }
  return response.bodyBytes;
}
