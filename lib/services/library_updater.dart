import 'dart:async';

import 'package:collection/collection.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/utils/connectivity.dart';
import 'package:mangayomi/providers/security_state_provider.dart';
import 'package:mangayomi/repositories/category_repository.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/services/ended_titles.dart';
import 'package:mangayomi/services/releases/airing_store.dart';
import 'package:mangayomi/services/releases/bangumi_store.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/library_update_rules.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/services/update_errors_provider.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/utils.dart' show getSource;

class LibraryUpdateResult {
  const LibraryUpdateResult({
    this.failures = const [],
    this.waiting = 0,
    this.attempted = const [],
    this.queued = 0,
    this.found = const {},
    this.skipped = 0,
    this.stopped = false,
    this.cutOffAt,
  });

  final List<UpdateError> failures;

  final int waiting;

  final List<int> attempted;

  final int queued;

  final Map<ItemType, ({int chapters, int titles})> found;

  final int skipped;

  final bool stopped;

  final int? cutOffAt;
}

@visibleForTesting
var stalledAfter = const Duration(seconds: 10);

@visibleForTesting
var overlapAfter = const Duration(milliseconds: 500);

class LibraryUpdateNotifier extends Notifier<bool> {
  var _stop = Completer<void>();

  @override
  bool build() => false;

  void begin() {
    _stop = Completer<void>();
    state = true;
  }

  void stop() {
    if (!_stop.isCompleted) _stop.complete();
    release();
  }

  void end() {
    release();
    state = false;
  }

  Completer<void>? _held;
  var _holds = 0;

  void hold() {
    if (!state) return;
    _holds++;
    _held ??= Completer<void>();
  }

  void release() {
    _held?.complete();
    _held = null;
  }

  Future<void> _refresh(Manga manga, Stopwatch time) async {
    final provider = updateMangaDetailProvider(
      mangaId: manga.id,
      isInit: false,
      showToast: false,
    );
    final holds = _holds;
    try {
      await ref.read(provider.future);
    } catch (_) {
      if (_holds == holds) rethrow;
      await _held?.future;
      time.reset();
      ref.invalidate(provider);
      await ref.read(provider.future);
    }
  }

  Future<LibraryUpdateResult> runUpdate({
    Future<bool> Function()? mayGoOn,
    required List<Manga> mangaList,
    required String itemtype,
    bool wholeLibrary = false,
    void Function(int done, int failed, int total)? onProgress,
    void Function(Manga? next)? onEntryDone,
    void Function(String check, Manga manga)? onCheck,
    void Function()? onLateDownloads,
  }) async {
    final stop = _stop;
    final asked = mangaList.length;
    await loadForUpdate();
    mangaList = filterForUpdate(mangaList, wholeLibrary: wholeLibrary);
    onProgress?.call(0, 0, mangaList.length);
    final settings = settingsRepository.current;
    final downloadNew = settings.downloadNewChapters ?? false;
    final includedCategories = existingCategoryIds(
      settings.downloadNewChaptersCategories ?? const [],
      [for (final category in categoryRepository.getAll()) category.id!],
    );
    final failures = <UpdateError>[];
    final attempted = <int>[];
    final left = {...mangaList};
    final stalls = <String?, (int, Object)>{};
    final checks = <String?, (String, Object)>{};
    var queued = 0, waiting = 0;
    final came = <ItemType, ({int chapters, int titles})>{};
    int? cutOffAt;
    Future<bool> cutOff() async {
      if (mayGoOn == null || await mayGoOn()) return false;
      cutOffAt ??= left.firstOrNull?.id;
      if (!stop.isCompleted) stop.complete();
      release();
      return true;
    }

    Future<void> updateOne(Manga manga) async {
      await _held?.future;
      if (stop.isCompleted || await cutOff() || stop.isCompleted) return;
      final time = Stopwatch()..start();
      try {
        if (stalls[manga.source] case (>= 3, final stall)) throw stall;
        if (checks[manga.source] case (final check, final refusal)
            when siteChecks.waitsForPerson(check)) {
          throw refusal;
        }
        final firstLoad = manga.neverLoaded;
        final before = firstLoad
            ? const <int>{}
            : chapterRepository.countedIdsOf(manga.id);
        final downloads =
            downloadNew &&
            before.isNotEmpty &&
            downloadsNewChaptersOf(
              manga,
              included: includedCategories,
              excluded:
                  settings.downloadNewChaptersExcludedCategories ?? const [],
            );
        if (!(manga.isLocalArchive ?? false) &&
            manga.lang != null &&
            manga.source != null &&
            getSource(
                  manga.lang!,
                  manga.source!,
                  manga.sourceId,
                  installedOnly: true,
                ) ==
                null) {
          throw const _SourceMissing();
        }
        await _refresh(manga, time);
        stalls.remove(manga.source);
        final found = before.isEmpty
            ? const <Chapter>[]
            : newChaptersSince(manga, before);
        if (found.isNotEmpty) {
          final (:chapters, :titles) =
              came[manga.itemType] ?? (chapters: 0, titles: 0);
          came[manga.itemType] = (
            chapters: chapters + found.length,
            titles: titles + 1,
          );
        }
        if (downloads) {
          final added = await downloadRepository.enqueueAll(
            found,
            byItself: true,
          );
          queued += added.length;
          if (stop.isCompleted && added.isNotEmpty) onLateDownloads?.call();
        }
      } catch (e) {
        if (stop.isCompleted || await cutOff() || stop.isCompleted) return;
        if (checkOf(e) case final check?) {
          checks[manga.source] = (check, e);
          waiting++;
          onCheck?.call(check, manga);
        }
        final stalled = stalls[manga.source]?.$1 ?? 0;
        if (time.elapsed >= stalledAfter) {
          stalls[manga.source] = (stalled + 1, e);
        } else if (stalled < 3) {
          stalls.remove(manga.source);
        }
        AppLogger.log("Failed to update $itemtype:", logLevel: LogLevel.error);
        AppLogger.log(e.toString(), logLevel: LogLevel.error);
        failures.add(
          UpdateError(
            mangaId: manga.id!,
            name: manga.name ?? "Unknown $itemtype",
            error: e is _SourceMissing
                ? localizedMessage(
                    (l) => l.source_not_installed_named(manga.source!),
                  )
                : failureInWords(e),
            problem: e is _SourceMissing
                ? UpdateError.notInstalled
                : sourceProblem(e).name,
          ),
        );
      }
      if (stop.isCompleted) return;
      if (manga.id != null) attempted.add(manga.id!);
      left.remove(manga);
      final done = mangaList.length - left.length;
      onEntryDone?.call(left.firstOrNull);
      onProgress?.call(done, failures.length, mangaList.length);
      BackgroundWork.report(
        BackgroundWorkKind.libraryUpdate,
        BackgroundWorkProgress(
          done: done,
          total: mangaList.length,
          detail: manga.name,
        ),
      );
    }

    BackgroundWork.begin(BackgroundWorkKind.libraryUpdate);
    try {
      await Future.any([
        runGrouped(mangaList, (manga) => manga.source, updateOne),
        stop.future,
      ]);
    } finally {
      BackgroundWork.end(BackgroundWorkKind.libraryUpdate);
    }
    return LibraryUpdateResult(
      failures: failures,
      waiting: waiting,
      attempted: attempted,
      queued: queued,
      found: came,
      skipped: asked - mangaList.length,
      stopped: stop.isCompleted,
      cutOffAt: cutOffAt,
    );
  }

  Future<LibraryUpdateResult?> autoUpdateIfDue({
    void Function(String check, Manga manga)? onCheck,
    void Function()? onLateDownloads,
  }) async {
    if (!ref.read(appUnlockedStateProvider)) return null;

    final settings = settingsRepository.current;
    if (!isLibraryUpdateDue(
      intervalHours: settings.autoLibraryUpdateInterval ?? 0,
      lastRun: settings.lastAutoLibraryUpdate,
      now: DateTime.now().millisecondsSinceEpoch,
      unfinished: settings.autoLibraryUpdateCursor != null,
    )) {
      return null;
    }

    if (state) return null;
    begin();

    try {
      final wifiOnly = settings.autoLibraryUpdateWifiOnly ?? true;
      Future<bool> mayGoOn() async {
        if (!wifiOnly) return !await isOffline();
        return isUnmetered(await Connectivity().checkConnectivity());
      }

      if (!await mayGoOn()) {
        AppLogger.log(
          "Scheduled library update skipped: offline or a metered connection.",
        );
        return null;
      }

      final entries = <Manga>[];
      for (final itemType in ItemType.values) {
        entries.addAll(
          await mangaRepository.getFavoritesNonLocalArchiveByItemType(itemType),
        );
      }
      entries.sort((a, b) => a.id!.compareTo(b.id!));
      final cursor = settings.autoLibraryUpdateCursor;
      if (cursor != null) {
        final due = DateTime.now().subtract(
          Duration(hours: settings.autoLibraryUpdateInterval!),
        );
        entries.removeWhere(
          (m) =>
              m.id! <= cursor &&
              (m.lastUpdate ?? 0) > due.millisecondsSinceEpoch,
        );
      }
      if (entries.isEmpty) {
        await _finishScheduledRun();
        return null;
      }

      AppLogger.log(
        "Starting scheduled library update (${entries.length} entries)...",
      );
      var sinceSaved = 0;
      final result = await runUpdate(
        mayGoOn: mayGoOn,
        mangaList: entries,
        itemtype: "Library",
        wholeLibrary: true,
        onCheck: onCheck,
        onLateDownloads: onLateDownloads,
        onEntryDone: (next) {
          if (next == null || ++sinceSaved < 10) return;
          sinceSaved = 0;
          settingsRepository.update(
            (s) => s.autoLibraryUpdateCursor = next.id! - 1,
          );
        },
      );
      if (result.cutOffAt case final next?) {
        await settingsRepository.update(
          (s) => s.autoLibraryUpdateCursor = next - 1,
        );
      } else {
        await _finishScheduledRun(whole: !result.stopped);
      }
      ref
          .read(updateErrorsProvider.notifier)
          .merge(result.attempted, result.failures);
      AppLogger.log(
        "Scheduled library update finished, ${result.failures.length} of "
        "${entries.length} failed.",
      );
      return result;
    } finally {
      end();
    }
  }

  Future<void> _finishScheduledRun({bool whole = true}) =>
      settingsRepository.update((s) {
        s.lastAutoLibraryUpdate = DateTime.now().millisecondsSinceEpoch;
        if (whole) noteLibraryChecked(s, ItemType.values);
        s.autoLibraryUpdateCursor = null;
      });
}

void noteLibraryChecked(Settings settings, Iterable<ItemType> kinds) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final before = settings.libraryCheckedAt ?? const [];
  settings.libraryCheckedAt = [
    for (final kind in ItemType.values)
      kinds.contains(kind) ? now : before.elementAtOrNull(kind.index) ?? 0,
  ];
}

class _SourceMissing implements Exception {
  const _SourceMissing();

  @override
  String toString() => 'the source is not installed';
}

List<Chapter> newChaptersSince(Manga manga, Set<int> before) {
  if (before.containsAll(chapterRepository.countedIdsOf(manga.id))) return [];
  final settings = settingsRepository.current;
  final hidden = settings.filterScanlatorList
      ?.where((f) => f.mangaId == manga.id)
      .expand((f) => f.scanlators ?? const <String>[]);
  final all = [...chapterRepository.getAllByMangaId(manga.id)]
    ..sort((a, b) => a.id!.compareTo(b.id!));
  return newChaptersToDownload(
    manga.name ?? '',
    all,
    {
      for (final c in all)
        if (!before.contains(c.id)) c.id,
    },
    hiddenScanlators: hidden ?? const [],
    skipDuplicates: settings.skipDuplicateChapters ?? true,
  );
}

Future<void> runGrouped<T>(
  Iterable<T> items,
  Object? Function(T item) groupOf,
  Future<void> Function(T item) work, {
  int atOnce = 4,
}) async {
  final groups = groupBy(
    items,
    groupOf,
  ).values.sorted((a, b) => b.length.compareTo(a.length));
  final next = groups.iterator;
  Future<void> worker() async {
    while (next.moveNext()) {
      final going = <Future<void>>{};
      for (final item in next.current) {
        late final Future<void> one;
        one = work(item).whenComplete(() => going.remove(one));
        going.add(one);
        await Future.any([
          ...going,
          if (going.length < 3) Future<void>.delayed(overlapAfter),
        ]);
      }
      await Future.wait(going);
    }
  }

  await Future.wait([for (var i = 0; i < atOnce; i++) worker()]);
}

Future<void> loadForUpdate() async {
  if (!(settingsRepository.current.webEpisodeInfo ?? true)) return;
  await airingStore.load();
  await bangumiStore.load();
}

List<Manga> filterForUpdate(
  List<Manga> mangaList, {
  bool wholeLibrary = false,
}) {
  final rules = LibraryUpdateRules.fromSettings(
    settingsRepository.current,
    skippedCategoryIds: wholeLibrary
        ? {
            for (final category in categoryRepository.getAll())
              if (category.shouldUpdate == false) category.id!,
          }
        : const {},
  );
  final now = DateTime.now();
  final counts = rules.needsChapterCounts;
  return [
    for (final manga in mangaList)
      if (rules.allows(
        manga,
        chapters: counts ? chapterRepository.countedByMangaId(manga.id) : 0,
        read: counts ? chapterRepository.countReadByMangaId(manga.id) : 0,
        ended: () => hasEndedInFull(manga),
        now: now,
      ))
        manga,
  ];
}

final libraryUpdateProvider = NotifierProvider<LibraryUpdateNotifier, bool>(
  LibraryUpdateNotifier.new,
);

const libraryUpdateIntervals = <int>[0, 12, 24, 48, 168];

bool isLibraryUpdateDue({
  required int intervalHours,
  required int? lastRun,
  required int now,
  bool unfinished = false,
}) {
  if (intervalHours <= 0) return false;
  if (unfinished) return true;
  return now - (lastRun ?? 0) >= intervalHours * Duration.millisecondsPerHour;
}
