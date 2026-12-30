import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/whole_file.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef KeptSynopsis = ({
  String source,
  String target,
  String text,
  bool shown,
});

class SynopsisTranslations {
  SynopsisTranslations({this._directory = getApplicationSupportDirectory});

  final Future<Directory> Function() _directory;

  Future<File> _file(int mangaId) async => File(
    p.join((await _directory()).path, 'synopsis_translations', '$mangaId.json'),
  );

  Future<void> forget(int mangaId) async {
    final file = await _file(mangaId);
    if (await file.exists()) await file.delete();
  }

  Future<KeptSynopsis?> load(int mangaId) async {
    try {
      final file = await _file(mangaId);
      if (!await file.exists()) return null;
      return switch (jsonDecode(await file.readAsString())) {
        {
          'source': final String source,
          'target': final String target,
          'text': final String text,
          'shown': final bool shown,
        } =>
          (source: source, target: target, text: text, shown: shown),
        _ => null,
      };
    } catch (e) {
      AppLogger.log('translation not read: $e', logLevel: LogLevel.warning);
      return null;
    }
  }

  Future<void> keep(int mangaId, KeptSynopsis kept) async {
    try {
      final file = await _file(mangaId);
      await file.writeWholeString(
        jsonEncode({
          'source': kept.source,
          'target': kept.target,
          'text': kept.text,
          'shown': kept.shown,
        }),
      );
    } catch (e) {
      AppLogger.log('translation not kept: $e', logLevel: LogLevel.warning);
    }
  }
}

final synopsisTranslations = SynopsisTranslations();
