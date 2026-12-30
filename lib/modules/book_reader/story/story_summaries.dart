import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/modules/book_reader/story/story_text.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/whole_file.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class StorySummaries {
  static Future<File> _file(String book, String language) async {
    final support = await getApplicationSupportDirectory();
    return File(p.join(support.path, 'story', '$book-$language.json'));
  }

  static Future<void> forget(int mangaId) async {
    final support = await getApplicationSupportDirectory();
    final folder = Directory(p.join(support.path, 'story'));
    if (!await folder.exists()) return;
    await for (final file in folder.list()) {
      if (file is File && p.basename(file.path).startsWith('$mangaId-')) {
        await file.remove();
      }
    }
  }

  static Future<StorySummary?> of(String book, String language) async {
    try {
      final file = await _file(book, language);
      if (!file.existsSync()) return null;
      final json = jsonDecode(await file.readAsString()) as Map;
      return (
        section: json['section'] as int,
        offset: json['offset'] as int,
        text: json['text'] as String,
      );
    } catch (e) {
      AppLogger.log('story so far: $e', logLevel: LogLevel.warning);
      return null;
    }
  }

  static Future<void> keep(
    String book,
    String language,
    StorySummary summary,
  ) async {
    try {
      final file = await _file(book, language);
      await file.writeWholeString(
        jsonEncode({
          'section': summary.section,
          'offset': summary.offset,
          'text': summary.text,
        }),
      );
    } catch (e) {
      AppLogger.log('story so far: $e', logLevel: LogLevel.warning);
    }
  }
}
