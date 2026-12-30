import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/library/providers/isar_providers.dart';

final librarySettingsProvider = Provider.autoDispose<Settings?>((ref) {
  ref.watch(
    getSettingsStreamProvider.select(
      (settings) => switch (settings.value) {
        final s? => jsonEncode(s.filterScanlatorList),
        null => null,
      },
    ),
  );
  return ref.read(getSettingsStreamProvider).value;
});

final chapterFiltersProvider = Provider.autoDispose<String?>(
  (ref) => ref.watch(
    getSettingsStreamProvider.select(
      (settings) => switch (settings.value) {
        final s? => jsonEncode([
          s.filterScanlatorList,
          s.chapterFilterUnreadList,
          s.chapterFilterBookmarkedList,
          s.chapterFilterDownloadedList,
        ]),
        null => null,
      },
    ),
  ),
);
