import 'dart:convert';

const trackersByName = {
  'mal': 1,
  'anilist': 2,
  'kitsu': 3,
  'simkl': 4,
  'bangumi': 7,
};

Map<String, int>? trackerIdsFrom(Object? value) {
  if (value is! Map) return null;
  final ids = <String, int>{};
  for (final name in trackersByName.keys) {
    final id = switch (value[name]) {
      final num id => id.toInt(),
      final String text => int.tryParse(text.trim()),
      _ => null,
    };
    if (id != null && id > 0) ids[name] = id;
  }
  return ids.isEmpty ? null : ids;
}

Map<int, int> decodeTrackerIds(String? kept) => {
  if (kept != null)
    for (final MapEntry(key: name, value: id)
        in (trackerIdsFrom(jsonDecode(kept)) ?? const {}).entries)
      trackersByName[name]!: id,
};

// kept['off'] holds unlink times, negated on relink. The newer one wins

Map<String, dynamic> _kept(String? kept) =>
    kept == null ? {} : jsonDecode(kept) as Map<String, dynamic>;

String? _encode(Map<String, dynamic> kept) =>
    kept.isEmpty ? null : jsonEncode(kept);

String? withSourceIds(String? kept, Map<String, int>? source) {
  if (source == null) return kept;
  return _encode(
    _kept(kept)
      ..removeWhere((name, _) => trackersByName.containsKey(name))
      ..addAll(source),
  );
}

Map<String, int> _off(Map<String, dynamic> kept) =>
    (kept['off'] as Map?)?.cast<String, int>() ?? const {};

Set<int> trackersTakenOff(String? kept) => {
  for (final MapEntry(key: name, value: at) in _off(_kept(kept)).entries)
    if (at > 0) ?trackersByName[name],
};

String? withTrackerTakenOff(String? kept, int syncId, bool off, int now) {
  final name = trackersByName.keys
      .where((name) => trackersByName[name] == syncId)
      .firstOrNull;
  if (name == null || trackersTakenOff(kept).contains(syncId) == off) {
    return kept;
  }
  final all = _kept(kept);
  all['off'] = {..._off(all), name: off ? now : -now};
  return jsonEncode(all);
}

bool seasonAsked(String? kept, int season) =>
    (_kept(kept)['seasonsAsked'] as List?)?.contains(season) ?? false;

String withSeasonAsked(String? kept, int season) {
  final all = _kept(kept);
  all['seasonsAsked'] = {...?all['seasonsAsked'] as List?, season}.toList();
  return jsonEncode(all);
}
