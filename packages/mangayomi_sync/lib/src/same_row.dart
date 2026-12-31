import 'dart:convert';

import 'store.dart';
import 'validation.dart';

class SameRows {
  SameRows(this._store);

  final SyncStore _store;

  StoredRow? byKey(String entity, String? naturalKey) => naturalKey == null
      ? null
      : _store.liveByNaturalKey(entity, naturalKey).firstOrNull;

  /// Text file section ids are positions, so match the name too
  StoredRow? chapterAt(String? key, Map<String, dynamic> row) {
    final file = row['archivePath'] as String? ?? '';
    if (key == null || !file.toLowerCase().endsWith('.txt')) {
      return byKey('chapters', key);
    }
    for (final stored in _store.liveByNaturalKey('chapters', key)) {
      if ((jsonDecode(stored.data!) as Map)['name'] == row['name']) {
        return stored;
      }
    }
    return null;
  }

  StoredRow? titleLike(Map<String, dynamic> row) {
    String language(Map row) => row['lang'] as String? ?? '';
    final wanted = language(row);
    for (final key in [
      mangaKey(row),
      mangaKey({...row, 'localKey': null}),
    ]) {
      if (key == null) continue;
      StoredRow? unsaid;
      for (final stored in _store.liveByNaturalKey('manga', key)) {
        final theirs = language(jsonDecode(stored.data!) as Map);
        if (theirs == wanted) return stored;
        if (wanted.isEmpty || theirs.isEmpty) unsaid ??= stored;
      }
      if (unsaid != null) return unsaid;
    }
    return null;
  }

  /// Older links have no natural key, so scan them
  StoredRow? linkOf(int manga, Object? syncId, Object? season) {
    if (syncId == null) return null;
    for (final stored in _store.liveChildren('tracks', manga)) {
      final link = jsonDecode(stored.data!) as Map;
      if (link['syncId'] == syncId && link['season'] == season) return stored;
    }
    return null;
  }

  /// Older hosts stored categories without a key, sometimes two per name
  StoredRow? categoryNamed(Map<String, dynamic> row) {
    StoredRow? same;
    for (final stored in _store.changes(
      entity: 'categories',
      deleted: false,
      after: 0,
      limit: maxRowsPerEntity,
    )) {
      final other = jsonDecode(stored.data!) as Map<String, dynamic>;
      if (other['name'] == row['name'] &&
          other['forItemType'] == row['forItemType'] &&
          (same == null || stored.clientId < same.clientId)) {
        same = stored;
      }
    }
    return same;
  }

  // Unit separator, not NUL: some stores cut a string at a NUL
  static String? mangaKey(Map<String, dynamic> row) {
    final link = row['link'] as String?;
    if (link == null || link.isEmpty) return null;
    final local = row['localKey'] as String? ?? '';
    final where = local.isEmpty ? link : '*/$local';
    return '${row['itemType']}\u001f${row['source'] ?? ''}\u001f$where';
  }

  static String? chapterKey(int manga, Map<String, dynamic> row) {
    final url = row['url'] as String?;
    if (url == null || url.isEmpty) return null;
    final file = row['archivePath'] as String? ?? '';
    return [manga, url, if (file.isNotEmpty) _inFolder(file)].join('\u001f');
  }

  static String _inFolder(String path) =>
      RegExp(r'^([/\\]|[A-Za-z]:)').hasMatch(path)
      ? path
      : path.substring(path.indexOf('/') + 1);
}
