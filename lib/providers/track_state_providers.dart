import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart' show WidgetRef;
import 'package:mangayomi/providers/settings_invalidation.dart';
import 'package:mangayomi/providers/tracker_sync.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'track_state_providers.g.dart';

@riverpod
class LastTracker extends _$LastTracker {
  @override
  int? build() {
    ref.watch(settingsRowProvider);
    return int.tryParse(
      settingsRepository.current.lastTrackerLibraryLocation ?? '',
    );
  }

  void set(int syncId) {
    state = syncId;
    settingsRepository.update((s) => s.lastTrackerLibraryLocation = '$syncId');
  }
}

Future<void> refreshTrackers(
  WidgetRef ref, {
  required bool Function() mounted,
}) async {
  final trackers = ref.read(trackersProvider);
  final sync = ref.read(trackerSyncProvider.notifier);
  final accounts = await trackRepository.getAllPreferencesWithSyncId();
  for (final account in accounts) {
    unawaited(trackers.of(account.syncId!).checkRefresh());
  }
  await Future<void>.delayed(const Duration(seconds: 3));
  if (mounted()) unawaited(sync.retryPending());
}
