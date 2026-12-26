import 'dart:convert';

import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/subtitles/subtitle_source.dart';

class SubtitleOptions {
  const SubtitleOptions({
    this.chosen = const [],
    this.off = const {},
    this.byItself = true,
  });

  factory SubtitleOptions.fromJson(Map json) => SubtitleOptions(
    chosen: [...?(json['languages'] as List?)?.cast<String>()],
    off: {
      for (final source in SubtitleSourceId.values)
        if ((json['off'] as List?)?.contains(source.name) ?? false) source,
    },
    byItself: json['byItself'] != false,
  );

  final List<String> chosen;
  final Set<SubtitleSourceId> off;

  final bool byItself;

  List<String> get languages {
    if (chosen.isNotEmpty) return chosen;
    final own = settingsRepository.currentOrNull?.defaultSubtitleLang;
    final first = switch (own?.languageCode) {
      null => 'en',
      'zh' =>
        const {'TW', 'HK', 'MO', 'Hant'}.contains(own!.countryCode)
            ? 'zh-Hant'
            : 'zh-Hans',
      final code => code,
    };
    return {first, 'zh-Hans', 'zh-Hant', 'en'}.toList();
  }

  SubtitleOptions copyWith({
    List<String>? chosen,
    Set<SubtitleSourceId>? off,
    bool? byItself,
  }) => SubtitleOptions(
    chosen: chosen ?? this.chosen,
    off: off ?? this.off,
    byItself: byItself ?? this.byItself,
  );

  Map<String, dynamic> toJson() => {
    if (chosen.isNotEmpty) 'languages': chosen,
    if (off.isNotEmpty) 'off': [for (final source in off) source.name],
    if (!byItself) 'byItself': false,
  };

  static SubtitleOptions read() {
    final kept = settingsRepository.currentOrNull?.subtitleSearch;
    if (kept == null) return const SubtitleOptions();
    try {
      return SubtitleOptions.fromJson(jsonDecode(kept) as Map);
    } catch (_) {
      return const SubtitleOptions();
    }
  }

  Future<void> save() =>
      settingsRepository.update((s) => s.subtitleSearch = jsonEncode(toJson()));
}
