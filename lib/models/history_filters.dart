import 'dart:convert';

import 'package:mangayomi/models/manga.dart';

class HistoryFilters {
  const HistoryFilters({
    this.unfinished = 0,
    this.inLibrary = 0,
    this.sources = const {},
  });

  final int unfinished;
  final int inLibrary;
  final Set<String> sources;

  bool get isOn => unfinished != 0 || inLibrary != 0 || sources.isNotEmpty;

  HistoryFilters copyWith({
    int? unfinished,
    int? inLibrary,
    Set<String>? sources,
  }) => HistoryFilters(
    unfinished: unfinished ?? this.unfinished,
    inLibrary: inLibrary ?? this.inLibrary,
    sources: sources ?? this.sources,
  );

  static Map<ItemType, HistoryFilters> decode(String? json) {
    if (json == null) return const {};
    try {
      final tabs = jsonDecode(json) as Map<String, dynamic>;
      return {
        for (final type in ItemType.values)
          if (tabs[type.name] case final Map<String, dynamic> tab)
            type: HistoryFilters(
              unfinished: tab['unfinished'] as int? ?? 0,
              inLibrary: tab['inLibrary'] as int? ?? 0,
              sources: {...?(tab['sources'] as List?)?.cast<String>()},
            ),
      };
    } on Object {
      return const {};
    }
  }

  static String encode(Map<ItemType, HistoryFilters> tabs) => jsonEncode({
    for (final MapEntry(key: type, value: filters) in tabs.entries)
      if (filters.isOn)
        type.name: {
          'unfinished': filters.unfinished,
          'inLibrary': filters.inLibrary,
          'sources': [...filters.sources],
        },
  });
}
