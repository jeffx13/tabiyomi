library;

import 'package:mangayomi/services/local_books/txt_book.dart';
import 'package:collection/collection.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/local_books/local_identity.dart';
import 'package:mangayomi/services/local_books/open_rules.dart'
    show isOutsideFolders;

bool isLocalTitle(Manga manga) =>
    manga.isLocalArchive == true && manga.source == 'local';

bool sendsTitle({
  required bool isLocal,
  required bool favorite,
  required int updatedAt,
}) => !isLocal || favorite || updatedAt > 0;

bool sendsTitleRows({required bool isLocal, required bool favorite}) =>
    !isLocal || favorite;

Map<int, String> localKeys(Iterable<Manga> titles) {
  final byKey = <(ItemType, String), int?>{};
  for (final title in titles) {
    final key = _keyOf(title.link ?? '');
    if (key.isEmpty) continue;
    byKey.update((title.itemType, key), (_) => null, ifAbsent: () => title.id);
  }
  return {for (final MapEntry(:key, :value) in byKey.entries) ?value: key.$2};
}

String? matchLocalTitle(String link, Iterable<String> links) {
  if (link.isEmpty) return null;
  final all = links.toList();
  if (all.contains(link)) return link;
  final key = _keyOf(link);
  if (key.isEmpty) return null;
  final found = [
    for (final l in all)
      if (_keyOf(l) == key) l,
  ];
  return found.length == 1 ? found.single : null;
}

bool mayBeOneFile(String a, String b) {
  final (x, y) = (_keyOf(a), _keyOf(b));
  return x.isEmpty || y.isEmpty || x == y;
}

String _keyOf(String path) =>
    isOutsideFolders(path) ? '' : relativeKey(path.replaceAll('\\', '/'));

typedef LocalChapterRow = ({int id, String path, String url, String name});

int? matchLocalChapter(
  Iterable<LocalChapterRow> rows, {
  required String path,
  required String url,
  required String name,
}) {
  final key = _keyOf(path);
  int? only(Iterable<LocalChapterRow> found) {
    final ids = found.take(2).toList();
    return ids.length == 1 ? ids.single.id : null;
  }

  if (key.isNotEmpty) {
    if (isTxtPath(path)) {
      return only(rows.where((r) => _keyOf(r.path) == key && r.name == name)) ??
          only(rows.where((r) => r.path.isEmpty && r.name == name));
    }
    final byPath = only(
      rows.where((r) => _keyOf(r.path) == key && r.url == url),
    );
    if (byPath != null) return byPath;
    return only(
      rows.where((r) => r.path.isEmpty && r.url == url && r.name == name),
    );
  }
  if (name.isEmpty) return null;
  return only(rows.where((r) => r.url == url && r.name == name));
}

bool titleSyncedFieldsChanged(Manga stored, Manga scanned) =>
    stored.name != scanned.name ||
    stored.author != scanned.author ||
    stored.artist != scanned.artist ||
    stored.description != scanned.description ||
    stored.status != scanned.status ||
    !const ListEquality<String>().equals(
      stored.genre ?? const [],
      scanned.genre ?? const [],
    );

bool chapterSyncedFieldsChanged(Chapter stored, Chapter scanned) =>
    stored.name != scanned.name || stored.number != scanned.number;

typedef LocalBooksSummary = ({int books, List<String> missingFolders});

LocalBooksSummary summarizeLocalBooks(
  Iterable<String> links,
  Set<String> configured,
) {
  var books = 0;
  final missing = <String>[];
  for (final link in links) {
    if (link.isEmpty) continue;
    books++;
    if (isOutsideFolders(link)) continue;
    final folder = folderOf(link.replaceAll('\\', '/'));
    if (!configured.contains(folder) && !missing.contains(folder)) {
      missing.add(folder);
    }
  }
  return (books: books, missingFolders: missing);
}
