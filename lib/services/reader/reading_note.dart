import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

abstract final class ReadingNote {
  static const lasts = Duration(hours: 4);

  static Future<File> file() async => File(
    p.join((await getApplicationSupportDirectory()).path, 'reading_note'),
  );

  static void write(File file, Chapter chapter, {DateTime? at}) =>
      file.writeAsStringSync(
        jsonEncode({
          'manga': chapter.mangaId,
          'chapter': chapter.id,
          'at': (at ?? DateTime.now()).toIso8601String(),
        }),
      );

  static void drop(File file) {
    if (file.existsSync()) file.deleteSync();
  }

  // Delete first, so a crashing chapter isn't reopened forever
  static Future<Chapter?> take(DateTime now) async {
    final note = await file();
    if (!note.existsSync()) return null;
    final text = note.readAsStringSync();
    drop(note);
    try {
      final {'manga': int manga, 'chapter': int chapter, 'at': String at} =
          jsonDecode(text) as Map<String, dynamic>;
      if (now.difference(DateTime.parse(at)) > lasts) return null;
      final read = historyRepository.findFirstByMangaId(manga)?.chapterId;
      return chapterRepository.findByIdSync(read ?? chapter) ??
          chapterRepository.findByIdSync(chapter);
    } catch (_) {
      return null;
    }
  }
}
