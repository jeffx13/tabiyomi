library;

import 'dart:io';

import 'package:mangayomi/models/manga.dart' show ItemType;
import 'package:mangayomi/services/local_books/local_file_classifier.dart';

String folderOf(String virtualPath) {
  final at = virtualPath.indexOf('/');
  return at < 0 ? virtualPath : virtualPath.substring(0, at);
}

String relativeKey(String virtualPath) {
  final at = virtualPath.indexOf('/');
  return at < 0 ? '' : virtualPath.substring(at + 1);
}

String rebaseFolder(String path, String from, String to) {
  if (path == from) return to;
  return path.startsWith('$from/') ? '$to${path.substring(from.length)}' : path;
}

String withoutPrivate(String path) =>
    path.startsWith('/private/') ? path.substring('/private'.length) : path;

String fileStamp(int size, int modifiedMs) => '$size:$modifiedMs';

Future<String> stampOf(String path) async {
  try {
    final stat = await File(path).stat();
    return fileStamp(stat.size, stat.modified.millisecondsSinceEpoch);
  } catch (_) {
    return '';
  }
}

/// iOS lists offloaded files though only a placeholder is there
({String stamp, int? modified})? listedFile({
  required bool exists,
  required bool offDevice,
  int size = 0,
  int? modified,
}) {
  if (!exists) return offDevice ? (stamp: '', modified: null) : null;
  return (
    stamp: offDevice || modified == null ? '' : fileStamp(size, modified),
    modified: modified,
  );
}

typedef SeenFile = ({String path, String stamp});
typedef FileRow = ({int id, String path, String stamp});

class TitleFilesPlan {
  const TitleFilesPlan({
    required this.added,
    required this.changed,
    required this.unstamped,
    required this.moved,
    required this.gone,
  });

  final List<SeenFile> added;

  final List<SeenFile> changed;

  final Map<String, String> unstamped;

  final Map<String, SeenFile> moved;

  final List<String> gone;
}

TitleFilesPlan planTitleFiles(Iterable<SeenFile> seen, Iterable<FileRow> rows) {
  final stored = <String, String>{};
  for (final row in rows) {
    final known = stored[row.path] ?? '';
    stored[row.path] = known.isNotEmpty ? known : row.stamp;
  }
  final seenPaths = {for (final f in seen) f.path};
  final added = <SeenFile>[];
  final changed = <SeenFile>[];
  final unstamped = <String, String>{};
  for (final file in seen) {
    final before = stored[file.path];
    if (before == null) {
      added.add(file);
    } else if (file.stamp.isEmpty) {
      continue;
    } else if (before.isEmpty) {
      unstamped[file.path] = file.stamp;
    } else if (before != file.stamp) {
      changed.add(file);
    }
  }
  final gone = [
    for (final path in stored.keys)
      if (!seenPaths.contains(path)) path,
  ];
  final moved = <String, SeenFile>{};
  for (final path in gone) {
    final stamp = stored[path]!;
    if (stamp.isEmpty) continue;
    final sameGone = gone.where((g) => stored[g] == stamp).length;
    final candidates = added.where((f) => f.stamp == stamp).toList();
    if (sameGone == 1 && candidates.length == 1) {
      moved[path] = candidates.single;
    }
  }
  final taken = {for (final f in moved.values) f.path};
  return TitleFilesPlan(
    added: [
      for (final f in added)
        if (!taken.contains(f.path)) f,
    ],
    changed: changed,
    unstamped: unstamped,
    moved: moved,
    gone: [
      for (final path in gone)
        if (stored[path]!.isNotEmpty && !moved.containsKey(path)) path,
    ],
  );
}

typedef TitleRef = ({String link, ItemType type});

String? reattachSource({
  required String link,
  required ItemType type,
  required Iterable<TitleRef> titles,
  required Set<String> configuredFolders,
  required Set<String> missing,
}) {
  final key = relativeKey(link);
  if (key.isEmpty) return null;
  final found = [
    for (final t in titles)
      if (t.link != link &&
          t.type == type &&
          relativeKey(t.link) == key &&
          (!configuredFolders.contains(folderOf(t.link)) ||
              missing.contains(t.link)))
        t.link,
  ];
  return found.length == 1 ? found.single : null;
}

typedef GoneTitle = ({String link, ItemType type, Set<String> stamps});

String? renamedSource({
  required ItemType type,
  required Set<String> stamps,
  required Iterable<GoneTitle> gone,
}) {
  if (stamps.isEmpty) return null;
  final found = [
    for (final t in gone)
      if (t.type == type && t.stamps.isNotEmpty && stamps.containsAll(t.stamps))
        t.link,
  ];
  return found.length == 1 ? found.single : null;
}

Set<String> missingTitles({
  required Iterable<String> titles,
  required Set<String> reachable,
  required Set<String> seen,
  Set<String> unsure = const {},
}) => {
  for (final link in titles)
    if (reachable.contains(folderOf(link)) &&
        !seen.contains(link) &&
        !unsure.contains(link))
      link,
};

/// iCloud can list a folder partly, one miss must not drop a title
class ScanMisses {
  final _counts = <String, int>{};

  Set<String> record({
    required Iterable<String> missed,
    required Iterable<String> seen,
    int times = 2,
  }) {
    for (final link in seen) {
      _counts.remove(link);
    }
    final gone = <String>{};
    for (final link in missed) {
      final n = (_counts[link] ?? 0) + 1;
      _counts[link] = n;
      if (n >= times) gone.add(link);
    }
    return gone;
  }
}

bool chapterHasProgress({
  bool? isRead,
  String? lastPageRead,
  String? position,
  String? annotations,
  bool? isBookmarked,
}) =>
    isRead == true ||
    isBookmarked == true ||
    (double.tryParse(lastPageRead ?? '') ?? 0) > 0 ||
    (position ?? '').isNotEmpty ||
    (annotations ?? '').isNotEmpty && annotations != '[]';

String folderCoverTag(String stamp) => 'folder:$stamp';

String epubCoverTag(String file, String stamp) => 'epub:$file:$stamp';

bool readFolderCover({
  required bool hasCover,
  required String? coverStamp,
  required String folderStamp,
}) =>
    coverStamp == null ? !hasCover : coverStamp != folderCoverTag(folderStamp);

String derivedCoverTag(String file, String stamp) => 'derived:$file:$stamp';

String? epubCoverFile(String? coverStamp) {
  if (coverStamp == null || !coverStamp.startsWith('epub:')) return null;
  final rest = coverStamp.substring('epub:'.length);
  if (rest.endsWith(':')) return rest.substring(0, rest.length - 1);
  final last = rest.lastIndexOf(':');
  final cut = last <= 0 ? -1 : rest.lastIndexOf(':', last - 1);
  return cut < 0 ? null : rest.substring(0, cut);
}

bool takeBookCover({
  required bool hasCover,
  required String? coverStamp,
  required String file,
}) {
  if (!hasCover) return true;
  final from = epubCoverFile(coverStamp);
  // Compare names only, the cover keeps the pre-rename folder path
  String name(String path) => path.substring(path.lastIndexOf('/') + 1);
  return from != null && compareFileNames(name(file), name(from)) <= 0;
}
