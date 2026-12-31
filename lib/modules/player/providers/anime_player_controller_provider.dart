import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_controller_mixin.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/providers/player_state_provider.dart';
import 'package:mangayomi/services/download_manager/delete_after_reading.dart';
import 'package:mangayomi/services/opened_videos.dart';
import 'package:mangayomi/services/reader/locked_chapters.dart';
import 'package:mangayomi/services/same_chapter.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'anime_player_controller_provider.g.dart';

final fullscreenProvider = StateProvider<bool>(() => false);

Duration keptPlaceOf(Chapter episode) {
  final position = int.tryParse(episode.lastPageRead ?? '') ?? 0;
  final total = int.tryParse(episode.duration ?? '') ?? 0;
  if (total > 0 && position >= total - 10000) return Duration.zero;
  return Duration(milliseconds: position);
}

@riverpod
class AnimeStreamController extends _$AnimeStreamController
    with ChapterControllerMixin {
  @override
  KeepAliveLink build({required Chapter episode}) {
    _sessionEpisode = chapterRepository.resolveForReading(episode);
    ref.onDispose(chapterRepository.retainForReading(this.episode));
    _around = null;
    if (this.episode.mangaId case final mangaId?) {
      final changes = [
        for (final change in [
          chapterRepository.watchNamesByMangaId(mangaId),
          settingsRepository.watch(),
          downloadRepository.watchDownloadedChanges(),
        ])
          change.listen((_) => _around = null),
      ];
      ref.onDispose(() {
        for (final change in changes) {
          change.cancel();
        }
      });
    }
    _keepAliveLink = ref.keepAlive();
    return _keepAliveLink!;
  }

  Chapter? _sessionEpisode;
  @override
  Chapter get episode => _sessionEpisode ?? super.episode;

  @override
  bool get listens => true;

  KeepAliveLink? _keepAliveLink;
  KeepAliveLink? get keepAliveLink => _keepAliveLink;

  @override
  Chapter get chapter => episode;

  @override
  bool get incognitoMode =>
      settingsRepository.current.incognitoMode! || (episode.isTrailer ?? false);

  ({Chapter? previous, Chapter? next})? _around;
  ({Chapter? previous, Chapter? next}) get _neighbours =>
      _around ??= readNeighbours();

  late final _library = librarysOwn(episode);
  late final Chapter? _own = _library?.rows.firstOrNull;

  @override
  (Manga, Chapter) counted(Chapter chapter) => switch (_own) {
    final own? when chapter.id == episode.id => (_library!.title, own),
    _ => super.counted(chapter),
  };

  @override
  ({Chapter? previous, Chapter? next}) readNeighbours() {
    final theirs = super.readNeighbours();
    final own = _own;
    if (own == null) return theirs;
    final (title: library, rows: _) = _library!;
    final ours = ChapterControllerMixin.neighboursIn(library, own);
    final there = Listing.of(getManga()), here = Listing.of(library);
    final downloadedOnly =
        settingsRepository.current.downloadedOnlyMode ?? false;
    Chapter? from(Chapter? chapter) => chapter == null || downloadedOnly
        ? chapter
        : there
                  .same(chapter, here)
                  .firstWhereOrNull((c) => lockOf(c) == null) ??
              chapter;
    final next = from(ours.next);
    if (next != null && next.mangaId == library.id && !downloadedOnly) {
      unawaited(_askTheirs());
    }
    return (
      previous: from(ours.previous) ?? theirs.previous,
      next: next ?? theirs.next,
    );
  }

  bool _asked = false;

  Future<void> _askTheirs() async {
    if (_asked) return;
    _asked = true;
    try {
      await ref.read(
        updateMangaDetailProvider(
          mangaId: getManga().id,
          isInit: false,
          showToast: false,
        ).future,
      );
    } catch (e) {
      AppLogger.log('[player] the other source did not answer: $e');
    }
    _around = null;
  }

  @override
  Future<void> setHistoryUpdate({
    int elapsedSeconds = 0,
    Chapter? of,
    bool glance = false,
    int characters = 0,
    int words = 0,
  }) async {
    if (isOpenedVideo(episode.manga.value)) return;
    await super.setHistoryUpdate(
      elapsedSeconds: elapsedSeconds,
      of: of,
      glance: glance,
      characters: characters,
      words: words,
    );
  }

  Chapter getPrevEpisode() => _neighbours.previous!;
  Chapter getNextEpisode() => _neighbours.next!;

  bool get hasPreviousEpisode => _neighbours.previous != null;
  bool get hasNextEpisode => _neighbours.next != null;

  Chapter? get lockedNext => hasNextEpisode
      ? null
      : switch (_library) {
          (:final title, :final rows) when rows.isNotEmpty =>
            title.lockedAfter(rows.first) ?? getManga().lockedAfter(episode),
          _ => getManga().lockedAfter(episode),
        };

  Duration getCurrentPosition() =>
      incognitoMode ? Duration.zero : keptPlaceOf(episode);

  bool _viewingFinished = false;

  bool _isWatched(Duration at, Duration total, {required bool soundOnly}) =>
      soundOnly
      ? at >= total - const Duration(seconds: 10)
      : at.inSeconds * 100 >=
            total.inSeconds * ref.read(markEpisodeAsSeenTypeStateProvider);

  void setCurrentPosition(
    Duration duration,
    Duration? totalDuration, {
    bool save = false,
    bool soundOnly = false,
  }) {
    if (incognitoMode) return;
    final placed =
        totalDuration != null &&
        totalDuration != Duration.zero &&
        duration != Duration.zero;
    final isWatch =
        placed && _isWatched(duration, totalDuration, soundOnly: soundOnly);
    if (_viewingFinished) {
      if (isWatch || !placed) return;
      _viewingFinished = false;
    }
    if (isWatch || save) {
      final ep = episode;
      final wasRead =
          (chapterRepository.findByIdSync(ep.id!) ?? ep).isRead ?? false;
      _viewingFinished = isWatch;
      ep.isRead = wasRead || isWatch;
      ep.lastPageRead = isWatch ? '0' : duration.inMilliseconds.toString();
      if (totalDuration != null && totalDuration > Duration.zero) {
        ep.duration = totalDuration.inMilliseconds.toString();
      }
      ep.updatedAt = DateTime.now().millisecondsSinceEpoch;
      chapterRepository.saveProgress(ep);
      if (_own case final own?) chapterRepository.copyPlace(ep, own.id!);
      if (isWatch && !wasRead) {
        episode.updateTrackChapterRead(ref);
        // Queue the delete, the player still has the file open
        queueDeleteAfterReading(ep);
      }
    }
  }

  /// Some backends report completed before the last position
  Future<bool> completeEpisode(
    Duration totalDuration, {
    Duration? reached,
    int elapsedSeconds = 0,
    bool soundOnly = false,
  }) async {
    final ended =
        reached == null ||
        totalDuration <= Duration.zero ||
        reached >= totalDuration - const Duration(seconds: 10) ||
        _isWatched(reached, totalDuration, soundOnly: soundOnly);
    if (incognitoMode) return ended;
    final completedPosition = !ended
        ? reached
        : totalDuration > Duration.zero
        ? totalDuration
        : Duration(milliseconds: int.tryParse(episode.lastPageRead ?? '') ?? 0);
    setCurrentPosition(
      completedPosition,
      totalDuration,
      save: true,
      soundOnly: soundOnly,
    );
    await setHistoryUpdate(elapsedSeconds: elapsedSeconds);
    return ended;
  }
}
