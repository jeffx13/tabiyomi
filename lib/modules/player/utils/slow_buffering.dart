import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

class SlowBuffering extends ValueNotifier<bool> {
  SlowBuffering(Player player, {this.also})
    : _buffering = player.state.buffering,
      super(false) {
    _events = player.stream.buffering.listen((buffering) {
      _buffering = buffering;
      _follow();
    });
    also?.addListener(_follow);
    _follow();
  }

  static const wait = Duration(milliseconds: 400);

  final ValueListenable<bool>? also;

  bool _buffering;
  late final StreamSubscription<bool> _events;
  Timer? _timer;

  void _follow() {
    if (_buffering || (also?.value ?? false)) {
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
