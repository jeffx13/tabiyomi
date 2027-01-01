import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

class SlowBuffering extends ValueNotifier<bool> {
  SlowBuffering(Player player, {this.also})
    : _buffering = player.state.buffering,
      _opening = player.state.playlist.medias.isEmpty,
      super(player.state.playlist.medias.isEmpty) {
    _events = player.stream.buffering.listen((buffering) {
      if (_buffering && !buffering) _opening = false;
      _buffering = buffering;
      _follow();
    });
    also?.addListener(_follow);
    _follow();
  }

  static const wait = Duration(milliseconds: 400);

  final ValueListenable<bool>? also;

  bool _buffering;
  bool _opening;
  late final StreamSubscription<bool> _events;
  Timer? _timer;

  void _follow() {
    if (_opening || _buffering || (also?.value ?? false)) {
      if (!value) _timer ??= Timer(wait, () => value = true);
    } else {
      _timer?.cancel();
      _timer = null;
      value = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    also?.removeListener(_follow);
    unawaited(_events.cancel());
    super.dispose();
  }
}
