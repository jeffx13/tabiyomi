import 'dart:convert';

import 'store.dart';
import 'tracker_ids.dart';

/// A removed bookmark leaves "1" in lastPageRead, which counts as touched
bool isChapterUntouched({
  required bool? isRead,
  required bool? isBookmarked,
  required String? lastPageRead,
  required String? position,
  required String? annotations,
}) =>
    isRead != true &&
    isBookmarked != true &&
    [lastPageRead, position, annotations].every((v) => (v ?? '').isEmpty);

const _marks = [
  'isRead',
  'isBookmarked',
  'lastPageRead',
  'position',
  'annotations',
];

const _schedule = [
  'due',
  'stability',
  'difficulty',
  'reviewedAt',
  'firstReviewedAt',
  'reviews',
  'lapses',
  'scheduledAt',
];

Map<String, dynamic>? mergeRows(
  String entity,
  Map<String, dynamic> row,
  StoredRow stored, {
  required bool newer,
  required bool met,
}) {
  final read = switch (entity) {
    'words' || 'manga' => true,
    'chapters' => _untouched(row) == newer,
    'tracks' => met || newer && !row.containsKey('season'),
    _ => met,
  };
  if (!read) return null;
  final other = jsonDecode(stored.data!) as Map<String, dynamic>;
  final (older, newest) = newer ? (other, row) : (row, other);
  if (entity == 'words') {
    num at(Map word) => word['scheduledAt'] as num? ?? 0;
    final kept = {
      if (at(older) > at(newest))
        for (final field in _schedule) field: older[field],
      for (final field in ['ankiSent', 'ankiNote'])
        if (newest[field] == null && older[field] != null) field: older[field],
    };
    return kept.isEmpty ? null : {...newest, ...kept};
  }
  if (entity == 'manga') {
    final ids = joinTrackerIds(
      newest['trackerIds'] as String?,
      older['trackerIds'] as String?,
    );
    final kept = {
      if (ids != newest['trackerIds']) 'trackerIds': ids,
      if (!newest.containsKey('releasePlan') && older['releasePlan'] != null)
        'releasePlan': older['releasePlan'],
      if (newest['seasons'] == null && older['seasons'] != null)
        'seasons': older['seasons'],
    };
    if (!met) return kept.isEmpty ? null : {...newest, ...kept};
    final inLibrary = newest['favorite'] == true || older['favorite'] != true
        ? newest
        : older;
    List categoriesOf(Map title) => title['categoryClientIds'] as List? ?? [];
    final categories = {...categoriesOf(newest), ...categoriesOf(older)};
    return kept.isEmpty &&
            identical(inLibrary, newest) &&
            categories.length == categoriesOf(newest).length
        ? null
        : {...inLibrary, ...kept, 'categoryClientIds': categories.toList()};
  }
  if (entity == 'tracks') {
    if (met && newest['unlisted'] == true && older['unlisted'] != true) {
      return {...older};
    }
    final kept = {
      for (final mark in ['season', 'unlisted'])
        if (!newest.containsKey(mark) && older[mark] != null) mark: older[mark],
    };
    if ((newest['lastChapterRead'] as num? ?? 0) > 0) kept.remove('unlisted');
    return kept.isEmpty ? null : {...newest, ...kept};
  }
  if (!_untouched(newest) || _untouched(older)) return null;
  return {
    ...newest,
    for (final mark in _marks)
      if (older.containsKey(mark)) mark: older[mark],
    'duration': ?newest['duration'] ?? older['duration'],
  };
}

bool _untouched(Map<String, dynamic> chapter) => isChapterUntouched(
  isRead: chapter['isRead'] as bool?,
  isBookmarked: chapter['isBookmarked'] as bool?,
  lastPageRead: chapter['lastPageRead'] as String?,
  position: chapter['position'] as String?,
  annotations: chapter['annotations'] as String?,
);
