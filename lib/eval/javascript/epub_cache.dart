import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/eval/source_deadline.dart';
import 'package:mangayomi/utils/save_download.dart';
import 'package:path/path.dart' as p;

Future<T> readEpub<T>(
  http.Client client,
  Directory directory,
  String url,
  Map<String, String>? headers,
  Future<T> Function(Uint8List bytes) read,
) async {
  final name = sha1.convert(url.codeUnits).toString();
  final file = File(p.join(directory.path, '$name.epub'));
  if (!await file.exists()) {
    final request = http.Request('GET', Uri.parse(url))
      ..headers.addAll(headers ?? const {});
    final response = await client.send(request);
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}', uri: request.url);
    }
    await saveDownload(
      response.stream,
      file,
      onReceived: (_) => sourceAnswered(),
    );
  }
  try {
    return await read(await file.readAsBytes());
  } catch (_) {
    await file.delete();
    rethrow;
  }
}

List<String> sectionNames(Iterable<String> names) {
  final times = <String, int>{};
  return [
    for (final name in names)
      switch (times.update(name, (n) => n + 1, ifAbsent: () => 1)) {
        1 => name,
        final n => '$name ($n)',
      },
  ];
}
