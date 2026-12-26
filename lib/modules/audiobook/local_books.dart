import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/book_voice/words.dart';
import 'package:mangayomi/services/local_books/local_file_classifier.dart';
import 'package:path/path.dart' as p;

typedef LocalBook = ({String title, String? file, Chapter chapter});

List<LocalBook> localBooks(String name) {
  final wanted = wordsOf(name).toSet();
  double like(String other) {
    final words = wordsOf(other).toSet();
    final shared = words.intersection(wanted).length;
    return shared == 0 ? 0 : shared / words.union(wanted).length;
  }

  final found = <(double, LocalBook)>[];
  for (final manga in mangaRepository.getLocalArchive()) {
    if (manga.itemType != ItemType.novel) continue;
    manga.chapters.loadSync();
    final files = <String, Chapter>{
      for (final chapter in manga.chapters)
        if (hasSections(chapter.archivePath ?? ''))
          chapter.archivePath!: chapter,
    };
    final title = manga.name ?? '';
    final score = like(title);
    for (final MapEntry(key: path, value: chapter) in files.entries) {
      found.add((
        score,
        (
          title: title,
          file: files.length > 1 ? p.basename(path) : null,
          chapter: chapter,
        ),
      ));
    }
  }
  found.sort((a, b) {
    final byName = b.$1.compareTo(a.$1);
    if (byName != 0) return byName;
    return '${a.$2.title}${a.$2.file}'.compareTo('${b.$2.title}${b.$2.file}');
  });
  return [for (final (_, book) in found) book];
}
