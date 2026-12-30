import 'dart:io';

import 'package:http/http.dart';
import 'package:mangayomi/utils/error_toast.dart';

List<int> _unzipped(List<int> bytes) {
  if (bytes.length >= 2 && bytes[0] == 0x1F && bytes[1] == 0x8B) {
    try {
      return gzip.decode(bytes);
    } catch (error, stackTrace) {
      recordError(error, stack: stackTrace, source: 'extension_store_service');
      return bytes;
    }
  }
  return bytes;
}

Future<List<int>> fetchIndexBytes(Client client, String url) async {
  final response = await client
      .get(Uri.parse(url))
      .timeout(const Duration(seconds: 60));
  if (response.statusCode != 200) {
    throw Exception(
      'The repository answered HTTP ${response.statusCode}: $url',
    );
  }
  final bytes = _unzipped(response.bodyBytes);
  if (bytes.isEmpty) throw unrecognizedIndex(url);
  return bytes;
}

FormatException unrecognizedIndex(String url) =>
    FormatException('Not a recognized extension index: $url');
