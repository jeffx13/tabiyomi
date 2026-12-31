import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/settings_invalidation.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/new_chapters/new_chapters.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'updates_last_seen_provider.g.dart';

final updatesRuleProvider = Provider.autoDispose<String>((ref) {
  String rule(Settings s) =>
      jsonEncode([s.skipDuplicateChapters, s.filterScanlatorList]);
  final now = rule(settingsRepository.current);
  final changes = settingsRepository.watch().listen((settings) {
    if (rule(settings) != now) ref.invalidateSelf();
  });
  ref.onDispose(changes.cancel);
  return now;
});

@riverpod
class UpdatesLastSeenState extends _$UpdatesLastSeenState {
  @override
  int build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.updatesLastSeenAt ?? 0;
  }

  void markSeen() => seenUntil(DateTime.now().millisecondsSinceEpoch);

  void seenUntil(int at) {
    state = at;
    settingsRepository
        .update((s) => s.updatesLastSeenAt = at)
        .then((_) => syncNewChapterBadge());
  }
}

bool isUpdatesLocation(String? location) =>
    location != null && Uri.tryParse(location)?.path == '/updates';
