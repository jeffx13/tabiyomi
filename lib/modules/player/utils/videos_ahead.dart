import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart' as riv;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/modules/player/utils/player_sleep.dart';
import 'package:mangayomi/services/get_video_list.dart';
import 'package:mangayomi/services/torrent_server.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/plays_on.dart';

typedef VideoList = (List<vid.Video>, bool, List<String>, Directory?);

class VideosAhead {
  VideosAhead(this._ref);

  final riv.WidgetRef _ref;

  static (Chapter, DateTime)? _handed;

  static Chapter? handedTo(int id) => switch (_handed) {
    (final next, final at)
        when next.id == id && playerClock().difference(at) < _kept =>
      next,
    _ => null,
  };

  (Chapter, riv.ProviderSubscription<Future<VideoList>>)? _asked;
  DateTime? _askedAt;

  bool _failed = false;

  static const _kept = Duration(minutes: 10);

  bool get stale =>
      _asked != null && playerClock().difference(_askedAt!) >= _kept;

  riv.ProviderSubscription<Future<VideoList>>? _playing;

  bool askedForNext = false;

  bool get waiting => _asked != null;
  bool holds(Chapter episode) => _asked?.$1.id == episode.id;

  riv.ProviderSubscription<Future<VideoList>> ask(Chapter episode) {
    if (stale || _failed) {
      drop();
      _ref.invalidate(getVideoListProvider(episode: episode));
    }
    if (_asked case final asked? when asked.$1.id == episode.id) {
      return asked.$2;
    }
    _asked?.$2.close();
    final videos = _ref.listenManual(
      getVideoListProvider(episode: episode).future,
      (_, _) {},
    );
    _askedAt = playerClock();
    _handed = (episode, _askedAt!);
    videos.read().then(
      (_) {},
      onError: (_) {
        _forget(episode);
        if (_asked?.$2 == videos) _failed = true;
      },
    );
    _asked = (episode, videos);
    return videos;
  }

  void take() {
    _playing?.close();
    _playing = _asked?.$2;
    _asked = null;
    askedForNext = false;
    _handed = null;
  }

  void drop() {
    close();
    _asked?.$2.close();
    _asked = null;
    _failed = false;
  }

  void close() => _forget(_asked?.$1);

  static void _forget(Chapter? episode) {
    if (_handed?.$1 == episode) _handed = null;
  }
}

class VideosForPage {
  VideosForPage(riv.ProviderContainer container, this.episode)
    : _held = container.listen(
        getVideoListProvider(episode: episode).future,
        (_, _) {},
      ) {
    _next?._held.close();
    _next = this;
    VideosAhead._handed = (episode, playerClock());
  }

  final Chapter episode;
  final riv.ProviderSubscription<Future<VideoList>> _held;
  late final Future<VideoList> _coming = _held.read();

  static VideosForPage? _next;

  Future<void> get there async {
    if ((await _coming).$1.isEmpty) {
      throw localizedMessage((l10n) => l10n.video_list_empty);
    }
  }

  static void taken() {
    final next = _next;
    if (next == null) return;
    _next = null;
    next._held.close();
    VideosAhead._forget(next.episode);
  }

  void drop() {
    if (_next == this) {
      _next = null;
      VideosAhead._forget(episode);
    }
    _held.close();
    unawaited(
      _coming.then((videos) {
        if (_next?.episode == episode) return;
        letGoOfTorrents(videos.$3, playerOpen: playerOpen.value);
      }, onError: (_) {}),
    );
  }
}

void letGoOfTorrents(List<String> hashes, {required bool playerOpen}) {
  if (playerOpen) return MTorrentServer.handOver(hashes);
  hashes.forEach(MTorrentServer().removeTorrent);
}
