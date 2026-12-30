import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';

class LibraryUpdateRules {
  const LibraryUpdateRules({
    this.skippedCategoryIds = const {},
    this.skipEnded = false,
    this.skipUnread = false,
    this.skipNotStarted = false,
  });

  factory LibraryUpdateRules.fromSettings(
    Settings settings, {
    Set<int> skippedCategoryIds = const {},
  }) => LibraryUpdateRules(
    skippedCategoryIds: skippedCategoryIds,
    skipEnded: settings.libraryUpdateSkipEnded ?? true,
    skipUnread: settings.libraryUpdateSkipUnread ?? false,
    skipNotStarted: settings.libraryUpdateSkipNotStarted ?? false,
  );

  final Set<int> skippedCategoryIds;

  final bool skipEnded;

  static const _stillLooked = Duration(days: 30);

  final bool skipUnread;

  final bool skipNotStarted;

  bool get needsChapterCounts => skipUnread || skipNotStarted;

  bool allows(
    Manga manga, {
    ({int all, int read}) chapters = (all: 0, read: 0),
    required bool Function() started,
    required bool Function() ended,
    required DateTime now,
  }) {
    if (manga.categories?.any(skippedCategoryIds.contains) ?? false) {
      return false;
    }
    if (manga.getsNothingMore) return false;
    if (skipEnded &&
        now.millisecondsSinceEpoch - (manga.lastUpdate ?? 0) <
            _stillLooked.inMilliseconds &&
        ended()) {
      return false;
    }
    if (skipUnread && chapters.read < chapters.all) return false;
    if (skipNotStarted && chapters.all > 0 && !started()) return false;
    return true;
  }
}

List<int> existingCategoryIds(Iterable<int> ids, Iterable<int> existing) {
  final live = existing.toSet();
  return [
    for (final id in ids)
      if (live.contains(id)) id,
  ];
}

bool downloadsNewChaptersOf(
  Manga manga, {
  required Iterable<int> included,
  required Iterable<int> excluded,
}) {
  final categories = manga.categories ?? const <int>[];
  if (categories.any(excluded.contains)) return false;
  return included.isEmpty || categories.any(included.contains);
}
