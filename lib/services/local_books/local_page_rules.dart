library;

import 'package:collection/collection.dart' show compareNatural;
import 'package:mangayomi/services/local_books/local_identity.dart'
    show folderOf;
import 'package:mangayomi/services/local_books/scan_report.dart';
import 'package:mangayomi/utils/pinyin.dart';

typedef LocalRow = ({int id, String name, String link, int lastUpdate});

bool listedOnLocalPage({
  required int id,
  required String link,
  required Set<String> folders,
  required Set<int> leaving,
}) => folders.contains(folderOf(link)) && !leaving.contains(id);

int compareLocalNames(String a, String b) =>
    compareNatural(nameToSortBy(a), nameToSortBy(b));

bool _matches(String name, String query) {
  final q = query.trim().toLowerCase();
  return q.isEmpty || name.toLowerCase().contains(q) || isSpelledLike(name, q);
}

List<int> arrangeLocalTitles(
  Iterable<LocalRow> rows, {
  String? folder,
  String query = '',
  bool latest = false,
}) {
  final shown = [
    for (final r in rows)
      if ((folder == null || folderOf(r.link) == folder) &&
          _matches(r.name, query))
        r,
  ];
  shown.sort((a, b) {
    if (latest && a.lastUpdate != b.lastUpdate) {
      return b.lastUpdate.compareTo(a.lastUpdate);
    }
    return compareLocalNames(a.name, b.name);
  });
  return [for (final r in shown) r.id];
}

List<UnreadableFile> unreadableToShow(
  Iterable<UnreadableFile> files, {
  required Set<String> titleLinks,
  required Set<String> folders,
  String? folder,
  String query = '',
}) {
  final seen = <String>{};
  return [
    for (final f in files)
      if (!titleLinks.contains(f.title) &&
          folders.contains(folderOf(f.title)) &&
          (folder == null || folderOf(f.title) == folder) &&
          _matches(unreadableName(f), query) &&
          seen.add(f.title))
        f,
  ];
}

String unreadableName(UnreadableFile file) {
  final name = file.title.split('/').last;
  final dot = name.lastIndexOf('.');
  return file.title == file.path && dot > 0 ? name.substring(0, dot) : name;
}

List<String> foldersWithTitles(Iterable<String> links, List<String> order) {
  final held = {for (final l in links) folderOf(l)};
  return [
    for (final name in order)
      if (held.contains(name)) name,
  ];
}

enum LocalEmpty { noMatch, cantReach, noFolder, noTitles }

LocalEmpty localEmpty({
  required bool searching,
  required int customFolders,
  required Iterable<FolderReport> reports,
}) {
  if (searching) return LocalEmpty.noMatch;
  if (reports.any((r) => r.reach != FolderReach.reachable)) {
    return LocalEmpty.cantReach;
  }
  return customFolders == 0 ? LocalEmpty.noFolder : LocalEmpty.noTitles;
}

List<String> unreachableFolders(Iterable<FolderReport> reports) => [
  for (final r in reports)
    if (r.reach != FolderReach.reachable) r.name,
];
