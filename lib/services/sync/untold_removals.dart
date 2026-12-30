import 'dart:math';

import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/repositories/category_repository.dart';
import 'package:mangayomi/repositories/changed_part_repository.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/repositories/update_repository.dart';
import 'package:mangayomi/repositories/vocabulary_repository.dart';

/// Send after the rows, the host reuses deleted ids for new rows
class UntoldRemovals {
  UntoldRemovals.read() : this._(const {});

  UntoldRemovals.fromNow()
    : this._({for (final part in changedPartRepository.getAll()) part.id!});

  UntoldRemovals._(this._before)
    : _parts = [for (final part in changedPartRepository.getAll()) part.id!],
      _ids = _recorded(_before);

  static const _entities = {
    ActionType.removeCategory: 'categories',
    ActionType.removeItem: 'manga',
    ActionType.removeChapter: 'chapters',
    ActionType.removeTrack: 'tracks',
    ActionType.removeHistory: 'histories',
    ActionType.removeUpdate: 'updates',
    ActionType.removeWord: 'words',
  };

  static Map<String, Set<int>> _recorded(Set<int> before) {
    final ids = <String, Set<int>>{};
    for (final part in changedPartRepository.getAll()) {
      if (before.contains(part.id)) continue;
      final entity = _entities[part.actionType];
      final id = part.clientId;
      if (entity != null && id != null) (ids[entity] ??= {}).add(id);
    }
    return ids;
  }

  final Set<int> _before;
  final List<int> _parts;
  final Map<String, Set<int>> _ids;

  late var _held = _ids;

  void readAgain() => _held = _recorded(_before);

  bool get anyCameBack =>
      _ids.entries.any((kind) => kind.value.any((id) => _isHere(kind.key, id)));

  static bool _isHere(String entity, int id) =>
      switch (entity) {
        'categories' => categoryRepository.getByClientId(id),
        'manga' => mangaRepository.getByClientId(id),
        'chapters' => chapterRepository.getByClientId(id),
        'tracks' => trackRepository.getByClientId(id),
        'histories' => historyRepository.getByClientId(id),
        'updates' => updateRepository.getByClientId(id),
        _ => vocabularyRepository.getByClientId(id),
      } !=
      null;

  bool _gone(String entity, Object? id) =>
      (_held[entity]?.contains(id) ?? false) && !_isHere(entity, id as int);

  bool holds(String entity, Map<String, dynamic> row) =>
      _gone(entity, row['clientId']);

  bool holdsTitleOf(Map<String, dynamic> row) =>
      _gone('manga', row['mangaClientId']);

  List<Map<String, dynamic>> requests(int maxRows) {
    final requests = <Map<String, dynamic>>[];
    for (final MapEntry(key: entity, value: ids) in _ids.entries) {
      final gone = [
        for (final id in ids)
          if (!_isHere(entity, id)) id,
      ];
      for (var at = 0; at < gone.length; at += maxRows) {
        final request = at ~/ maxRows;
        if (requests.length <= request) requests.add({'deleted': {}});
        (requests[request]['deleted'] as Map)[entity] = gone.sublist(
          at,
          min(at + maxRows, gone.length),
        );
      }
    }
    return requests;
  }

  Future<void> clear() => changedPartRepository.deleteIds(_parts);
}
