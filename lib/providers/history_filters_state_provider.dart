import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/history_filters.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/settings_invalidation.dart';
import 'package:mangayomi/repositories/settings_repository.dart';

class ActivityFiltersState extends Notifier<HistoryFilters> {
  ActivityFiltersState(this._stored, this._store);

  final String? Function(Settings settings) _stored;
  final void Function(Settings settings, String json) _store;

  @override
  HistoryFilters build() {
    ref.watch(settingsRowProvider);
    return HistoryFilters.decode(_stored(settingsRepository.current));
  }

  void set(HistoryFilters filters) {
    state = filters;
    settingsRepository.update((s) => _store(s, filters.encode()));
  }
}

final historyFiltersProvider =
    NotifierProvider<ActivityFiltersState, HistoryFilters>(
      () => ActivityFiltersState(
        (s) => s.historyFilters,
        (s, json) => s.historyFilters = json,
      ),
    );

final updatesFiltersProvider =
    NotifierProvider<ActivityFiltersState, HistoryFilters>(
      () => ActivityFiltersState(
        (s) => s.updatesFilters,
        (s, json) => s.updatesFilters = json,
      ),
    );
