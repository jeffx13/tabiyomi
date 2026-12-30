import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/repositories/tracker_library_cache_repository.dart';
import 'package:mangayomi/services/discovery/mangaupdates_discovery.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/localized_message.dart';

const publicShelfAge = Duration(hours: 6);

class TrackerShelf {
  const TrackerShelf({
    required this.key,
    required this.title,
    required this.syncId,
    required this.itemType,
    required this.load,
    this.status,
    this.maxAge,
    this.cover,
    this.onTap,
  });

  final String key;

  final String title;
  final int syncId;
  final ItemType itemType;
  final Future<List<TrackSearch>> Function() load;

  final TrackStatus? status;

  final Duration? maxAge;

  final Future<String?> Function(TrackSearch entry)? cover;

  final FutureOr<void> Function(BuildContext context, TrackSearch entry)? onTap;

  bool get onDevice => syncId == TrackerProviders.local.syncId;
}

class ShelfContents extends ChangeNotifier {
  ShelfContents(this.shelf);

  TrackerShelf shelf;

  List<TrackSearch> entries = const [];

  DateTime? came;

  Object? error;

  bool get failed => error != null && came == null;

  bool get isEmpty => came != null && entries.isEmpty;

  int _asked = 0;
  bool _asking = false;
  bool _closed = false;

  final _covers = <int?>{};
  final _found = <int, String>{};
  Timer? _keeping;

  @override
  void dispose() {
    _closed = true;
    _keepCovers();
    super.dispose();
  }

  Future<void> findCover(TrackSearch entry) async {
    final find = shelf.cover;
    final id = entry.mediaId;
    if (find == null || id == null || (entry.coverUrl ?? '').isNotEmpty) return;
    if (!_covers.add(id)) return;
    final String? url;
    try {
      url = await find(entry);
    } catch (_) {
      return;
    }
    if (url == null || url.isEmpty) return;
    entry.coverUrl = url;
    _found[id] = url;
    if (_closed) return _keepCovers();
    _keeping ??= Timer(const Duration(seconds: 1), _keepCovers);
    notifyListeners();
  }

  void _keepCovers() {
    _keeping?.cancel();
    _keeping = null;
    if (_found.isEmpty) return;
    unawaited(trackerLibraryCacheRepository.putCovers(shelf.key, {..._found}));
    _found.clear();
  }

  Future<void> look() async {
    if (_asking) return;
    if (shelf.maxAge == null) {
      if (came == null || shelf.onDevice) await ask();
    } else if (_recall()) {
      await ask();
    }
  }

  bool _recall() {
    final maxAge = shelf.maxAge;
    if (maxAge == null) return false;
    final kept = trackerLibraryCacheRepository.find(shelf.key);
    if (kept == null) return true;
    entries = kept.tracks;
    came = kept.savedAt;
    return kept.due || DateTime.now().difference(kept.savedAt) >= maxAge;
  }

  String get failure {
    final error = this.error!;
    final who = shelf.syncId == mangaUpdatesSyncId
        ? 'MangaUpdates'
        : trackInfos(shelf.syncId).$2;
    return switch (sourceProblem(error)) {
      SourceProblem.siteDown ||
      SourceProblem.timedOut ||
      SourceProblem.noConnection ||
      SourceProblem.siteNotFound => localizedMessage(
        (l10n) => l10n.failed_not_answering(who),
      ),
      _ when '$error'.contains(_bareStatus) => localizedMessage(
        (l10n) => l10n.failed_not_answering(who),
      ),
      _ when _unreadable(error) => localizedMessage(
        (l10n) => l10n.answer_unreadable(who),
      ),
      _ => '$who: ${failureInWords(error)}',
    };
  }

  static bool _unreadable(Object error) =>
      error is Error || error is FormatException;

  static final _bareStatus = RegExp(r'is unavailable: (answered )?HTTP \d+$');

  Future<void> ask() async {
    final mine = ++_asked;
    _asking = true;
    if (error != null) {
      error = null;
      notifyListeners();
    }
    try {
      final found = await Future.sync(shelf.load);
      if (_closed || mine != _asked) return;
      final had = {for (final entry in entries) entry.mediaId: entry.coverUrl};
      for (final entry in found) {
        if ((entry.coverUrl ?? '').isEmpty) {
          entry.coverUrl = had[entry.mediaId];
        }
      }
      _covers.clear();
      entries = found;
      came = DateTime.now();
      notifyListeners();
      if (shelf.maxAge != null) {
        await trackerLibraryCacheRepository.put(shelf.key, found);
      }
    } catch (e, stack) {
      if (_unreadable(e)) {
        recordError(e, stack: stack, source: 'tracker lists');
      }
      if (_closed || mine != _asked) return;
      error = e;
      notifyListeners();
    } finally {
      if (mine == _asked) _asking = false;
    }
  }
}

void tellOldShown(Iterable<ShelfContents> asked) {
  for (final contents in asked) {
    if (contents.error case final error? when !contents.failed) {
      toastError(error, source: 'tracker lists', message: contents.failure);
      return;
    }
  }
}
