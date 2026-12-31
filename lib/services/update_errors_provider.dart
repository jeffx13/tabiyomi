import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/settings_invalidation.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/connectivity.dart';

UpdateError updateErrorOf(Manga manga, Object error) => UpdateError(
  mangaId: manga.id!,
  name: manga.name ?? '',
  error: failureInWords(error),
  problem: sourceProblem(error).name,
  status: error is SourceFailure ? error.status : null,
  check: checkOf(error),
  at: DateTime.now().millisecondsSinceEpoch,
);

List<UpdateError> mergeUpdateErrors(
  List<UpdateError> errors,
  Iterable<int> attempted,
  List<UpdateError> failures,
) {
  final tried = attempted.toSet();
  return [...errors.where((e) => !tried.contains(e.mangaId)), ...failures];
}

final updateErrorsProvider =
    NotifierProvider<UpdateErrorsNotifier, List<UpdateError>>(
      UpdateErrorsNotifier.new,
    );

class UpdateErrorsNotifier extends Notifier<List<UpdateError>> {
  @override
  List<UpdateError> build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.updateErrorsList ?? const [];
  }

  void merge(Iterable<int> attempted, List<UpdateError> failures) {
    final loaded = {
      for (final manga in mangaRepository.getAllByIds([
        for (final e in failures) e.mangaId,
      ]).nonNulls)
        manga.id: manga.lastUpdate ?? 0,
    };
    state = mergeUpdateErrors(state, attempted, [
      for (final e in failures)
        if ((loaded[e.mangaId] ?? 0) <= (e.at ?? 0)) e,
    ]);
    _persist();
  }

  Future<void> note(Manga asked, Object error) async {
    if (await isOffline()) return;
    final manga = mangaRepository.findById(asked.id!);
    if (manga == null ||
        manga.source != asked.source ||
        manga.link != asked.link) {
      return;
    }
    ref.read(_metProvider.notifier).put(manga.id!, updateErrorOf(manga, error));
  }

  void remove(int mangaId) {
    ref.read(_metProvider.notifier).put(mangaId, null);
    if (!state.any((e) => e.mangaId == mangaId)) return;
    state = state.where((e) => e.mangaId != mangaId).toList();
    _persist();
  }

  void prune() {
    final inLibrary = {
      for (final manga in mangaRepository.getAllByIds([
        for (final e in state) e.mangaId,
      ]).nonNulls)
        if (manga.favorite ?? false) manga.id,
    };
    if (state.every((e) => inLibrary.contains(e.mangaId))) return;
    state = [
      for (final e in state)
        if (inLibrary.contains(e.mangaId)) e,
    ];
    _persist();
  }

  void clear(Set<int> mangaIds) {
    state = [
      for (final e in state)
        if (!mangaIds.contains(e.mangaId)) e,
    ];
    _persist();
  }

  void _persist() {
    settingsRepository.update((s) => s.updateErrorsList = [...state]);
  }
}

final _metProvider = NotifierProvider<_Met, Map<int, UpdateError>>(_Met.new);

class _Met extends Notifier<Map<int, UpdateError>> {
  @override
  Map<int, UpdateError> build() => const {};

  void put(int mangaId, UpdateError? failure) {
    if (failure == null && !state.containsKey(mangaId)) return;
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (key != mangaId) key: value,
      mangaId: ?failure,
    };
  }
}

final titleTroubleProvider = Provider.autoDispose.family<UpdateError?, int>((
  ref,
  mangaId,
) {
  final met = ref.watch(_metProvider.select((met) => met[mangaId]));
  final updating = ref
      .watch(updateErrorsProvider)
      .firstWhereOrNull(
        (e) => e.mangaId == mangaId && e.problem != UpdateError.notInstalled,
      );
  return (updating?.at ?? 0) > (met?.at ?? 0) ? updating : met ?? updating;
});
