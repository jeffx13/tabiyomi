import 'dart:convert';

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

  static HistoryFilters decode(String? json) {
    if (json == null) return const HistoryFilters();
    try {
      final kept = jsonDecode(json) as Map<String, dynamic>;
      return HistoryFilters(
        unfinished: kept['unfinished'] as int? ?? 0,
        inLibrary: kept['inLibrary'] as int? ?? 0,
        sources: {...?(kept['sources'] as List?)?.cast<String>()},
      );
    } on Object {
      return const HistoryFilters();
    }
  }

  String encode() => jsonEncode({
    if (unfinished != 0) 'unfinished': unfinished,
    if (inLibrary != 0) 'inLibrary': inLibrary,
    if (sources.isNotEmpty) 'sources': [...sources],
  });
}
