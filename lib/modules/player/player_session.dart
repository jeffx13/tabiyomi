import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/services/now_playing.dart';
import 'package:mangayomi/utils/once_built.dart';
import 'package:mangayomi/utils/plays_on.dart';

abstract interface class SessionPlayer {
  Chapter get episode;
  String? get part;
  double? get progress;
  bool get playing;
  bool get loading;
  String? get notice;
  void toggle();
  void skipBack();

  bool leavePage();

  void forget();

  void showAgain(Chapter wanted);

  void finish({required bool save});
}

abstract interface class PlayerHome {
  void take(PlayerSession session);
}

class PlayerSession extends ChangeNotifier implements PlaysOn {
  PlayerSession(this.opened, {Object? host}) : host = ValueNotifier(host);

  static PlayerHome? home;

  static PlayerSession? _kept;
  static PlayerSession? get kept => _kept;
  bool get isKept => _kept == this;

  final Chapter opened;

  final view = GlobalKey();

  final ValueNotifier<Object?> host;

  SessionPlayer? _player;

  (String, VoidCallback)? _failed;

  void attach(SessionPlayer player) {
    _player = player;
    _failed = null;
  }

  void detach(SessionPlayer player) {
    if (_player == player) _player = null;
  }

  void failed(String said, {required VoidCallback retry}) {
    _failed = (said, retry);
    changed();
  }

  void changed() {
    if (isKept) notifyListeners();
  }

  bool leave() {
    if (isKept) return true;
    if (home == null || !(_player?.leavePage() ?? false)) return false;
    _keep(this);
    return true;
  }

  void forget() => _player?.forget();

  void start() {
    _keep(this);
    home?.take(this);
    NowPlaying.claim(this, (command, _) {
      if (command == NowPlayingCommand.replaced && _player == null) end();
    }, video: true);
  }

  bool holds(Chapter wanted) =>
      wanted.id == episode.id ||
      _player != null && wanted.mangaId == episode.mangaId;

  void showOn(Object page, Chapter wanted) {
    _keep(null);
    host.value = page;
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => _player?.showAgain(wanted),
    );
  }

  static void _keep(PlayerSession? session) {
    _kept = session;
    // The router may close a page while it builds
    onceBuilt(() => playsOn.value = _kept);
  }

  @override
  Chapter get episode => _player?.episode ?? opened;
  @override
  String? get part => _player?.part;
  @override
  double? get progress => _player?.progress;
  @override
  bool get playing => _player?.playing ?? _failed == null;
  @override
  bool get loading => _player?.loading ?? _failed == null;
  @override
  String? get notice => _player?.notice ?? _failed?.$1;

  @override
  void toggle() {
    if (_player case final player?) return player.toggle();
    final failed = _failed;
    if (failed == null) return end();
    _failed = null;
    failed.$2();
    changed();
  }

  @override
  void skipBack() => _player?.skipBack();

  @override
  void end({bool save = true}) {
    if (!isKept) return;
    _player?.finish(save: save);
    NowPlaying.release(this);
    _keep(null);
    if (host.value == home) host.value = null;
  }
}
