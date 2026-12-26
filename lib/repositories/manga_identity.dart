import 'package:mangayomi/models/manga.dart';

Manga? matchBrowsedTitle(Iterable<Manga> candidates, Manga wanted) {
  Manga? match;
  for (final row in candidates) {
    if (row.sourceId != null && row.sourceId != wanted.sourceId) continue;
    if (wanted.link != null
        ? row.link == wanted.link
        : row.name == wanted.name) {
      if (row.favorite ?? false) return row;
      match ??= row;
    }
  }
  return match;
}

bool canMigrateToSource(Manga existing, Manga added) =>
    added.sourceId != null &&
    added.link != null &&
    !(existing.isLocalArchive ?? false);

String duplicateOrigin(Manga existing, String? sourceName) =>
    (existing.isLocalArchive ?? false)
    ? (existing.link ?? '').split('/').first
    : sourceName ?? '';
