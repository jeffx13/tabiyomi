import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:mangayomi/modules/player/utils/temporary_playback_speed.dart';
import 'package:mangayomi/modules/player/widgets/player_levels.dart';
import 'package:mangayomi/modules/player/widgets/player_overlay_surface.dart';
import 'package:mangayomi/modules/player/widgets/player_route.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

class SwipeSeek extends ChangeNotifier {
  SwipeSeek(this._player);

  final Player _player;

  Duration by = Duration.zero;

  Duration? to;
  bool shown = false;

  bool cancelling = false;
  static const _pull = 64.0;

  Offset? _from;
  Duration _start = Duration.zero;

  Duration get from => shown ? _start : _player.state.position;

  static const _sensitivity = 7500;

  void timeline(Duration by) {
    final position = _player.state.position;
    if (!shown) _start = position;
    this.by = position + by - _start;
    shown = true;
    notifyListeners();
  }

  void drag(Offset at) {
    final from = _from;
    if (from == null) {
      _from = at;
      _start = Duration(seconds: _player.state.position.inSeconds);
      by = Duration.zero;
      return;
    }

    final duration = _player.state.duration.inSeconds;
    final position = _start.inSeconds;
    if (duration == 0) return;
    final cancel = from.dy - at.dy > _pull;
    if (cancel != cancelling) HapticFeedback.selectionClick();
    cancelling = cancel;

    final span = min(duration, 30 * 60);
    final seconds = -((from.dx - at.dx) * span / _sensitivity).round();
    final target = (position + seconds).clamp(0, duration);
    by = Duration(seconds: target - position);
    to = Duration(seconds: target);
    shown = true;
    notifyListeners();
  }

  void end({bool seek = true}) {
    if (to case final to? when seek && !cancelling) _player.seek(to);
    _from = null;
    clear();
  }

  void clear() {
    by = Duration.zero;
    to = null;
    shown = cancelling = false;
    notifyListeners();
  }
}

class PlayerGestures extends StatefulWidget {
  const PlayerGestures({
    super.key,
    required this.speed,
    required this.swipe,
    required this.levels,
    required this.locked,
    required this.scrimFade,
    required this.scrimHeight,
    required this.onTap,
    required this.onDoubleTap,
    required this.onSwipeStart,
    required this.onSwipeEnd,
    this.pullsDown = false,
    this.onPinch,
    this.onHold,
  });

  final HeldSpeed speed;
  final SwipeSeek swipe;
  final PlayerLevels levels;

  final ValueListenable<bool> locked;
  final Animation<double> scrimFade;
  final double scrimHeight;
  final VoidCallback onTap;
  final void Function({required bool forward}) onDoubleTap;
  final VoidCallback onSwipeStart;
  final VoidCallback onSwipeEnd;

  final bool pullsDown;

  final void Function({required bool fill})? onPinch;

  final bool Function(Offset at)? onHold;

  @override
  State<PlayerGestures> createState() => _PlayerGesturesState();
}

class _PlayerGesturesState extends State<PlayerGestures> {
  static const double _inset = 16;
  static const _slideSensitivity = 500;

  static const _volumeEdge = 1 / 4;

  PlayerPull? _pull;
  bool _pulls = false;

  Offset? _tapPosition;

  final _fingers = <int, Offset>{};

  double _spread = 0;
  bool _pinching = false, _pinched = false;

  void _fingerDown(PointerDownEvent event) {
    _fingers[event.pointer] = event.position;
    if (_fingers.length != 2 || widget.onPinch == null) return;
    final [a, b] = _fingers.values.toList();
    _spread = (a - b).distance;
    _pinching = true;
    _pinched = false;
    widget.speed.end();
    if (widget.swipe.shown) _endSwipe(seek: false);
  }

  void _fingerMoved(PointerMoveEvent event) {
    _fingers[event.pointer] = event.position;
    if (!_pinching || _pinched || _fingers.length != 2) return;
    final [a, b] = _fingers.values.toList();
    final by = (a - b).distance - _spread;
    if (by.abs() < kScaleSlop * 2 || widget.locked.value) return;
    _pinched = true;
    widget.onPinch!(fill: by > 0);
  }

  void _fingerUp(PointerEvent event) {
    _fingers.remove(event.pointer);
    if (_fingers.isEmpty) _pinching = false;
  }

  void _hold(LongPressStartDetails details) {
    if (_pinching) return;
    if (!widget.locked.value &&
        (widget.onHold?.call(details.globalPosition) ?? false)) {
      return;
    }
    widget.speed.start(details.localPosition.dy);
  }

  double get _left => isSideways(MediaQuery.sizeOf(context)) ? 0 : _inset;

  bool _atRight(Offset position, {double share = 1 / 2}) =>
      position.dx + _left > MediaQuery.sizeOf(context).width * (1 - share);

  void _slideDown(DragDownDetails details) {
    final at = details.localPosition;
    _pulls = widget.pullsDown && !_atRight(at, share: _volumeEdge);
    if (!_pulls) {
      widget.levels.dragDown(onVolume: widget.pullsDown || _atRight(at));
    }
  }

  void _slide(DragUpdateDetails details) {
    if (widget.locked.value || _pinching) return;
    if (_pulls) {
      (_pull ??= PlayerPull.start(context))?.by(details.delta.dy);
    } else {
      widget.levels.drag(details.delta.dy / _slideSensitivity);
    }
  }

  void _slideUp([double velocity = 0]) {
    _pull?.end(velocity);
    _pull = null;
  }

  @override
  void dispose() {
    _pull?.drop();
    super.dispose();
  }

  void _endSwipe({bool seek = true}) {
    widget.swipe.end(seek: seek);
    widget.onSwipeEnd();
  }

  @override
  Widget build(BuildContext context) {
    final speed = widget.speed;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _fingerDown,
      onPointerMove: _fingerMoved,
      onPointerUp: _fingerUp,
      onPointerCancel: _fingerUp,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              onLongPressStart: _hold,
              onLongPressMoveUpdate: (d) => speed.move(d.localPosition.dy),
              onLongPressEnd: (_) => speed.end(),
              onLongPressCancel: speed.end,
              child: Stack(
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: widget.scrimHeight,
                    child: IgnorePointer(
                      child: FadeTransition(
                        opacity: widget.scrimFade,
                        child: const PlayerTopScrim(),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerCancel: (_) => speed.end(),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned.fill(
            left: _left,
            top: _inset,
            right: _inset,
            bottom: _inset,
            child: GestureDetector(
              excludeFromSemantics: true,
              onTap: widget.onTap,
              onDoubleTapDown: (d) => _tapPosition = d.localPosition,
              onDoubleTap: () => widget.onDoubleTap(
                forward: _tapPosition != null && _atRight(_tapPosition!),
              ),
              // Keep on top, or the slide gesture wins the long press
              onLongPressStart: _hold,
              onLongPressMoveUpdate: (d) => speed.move(d.localPosition.dy),
              onLongPressEnd: (_) => speed.end(),
              onLongPressCancel: speed.end,
              onHorizontalDragUpdate: (details) {
                if (widget.locked.value || _pinching) return;
                if (!widget.swipe.shown) widget.onSwipeStart();
                widget.swipe.drag(details.localPosition);
              },
              onHorizontalDragEnd: (_) =>
                  _endSwipe(seek: !widget.locked.value && !_pinching),
              onHorizontalDragCancel: () => _endSwipe(seek: false),
              onVerticalDragDown: _slideDown,
              onVerticalDragUpdate: _slide,
              onVerticalDragEnd: (d) => _slideUp(d.velocity.pixelsPerSecond.dy),
              onVerticalDragCancel: _slideUp,
              child: Listener(
                // A call can cancel the pointer after the long press
                behavior: HitTestBehavior.translucent,
                onPointerCancel: (_) => speed.end(),
                child: Container(color: Colors.transparent),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class HeldSpeed extends ValueNotifier<double?> {
  HeldSpeed(this._player, {required this.slides}) : super(null);

  final Player _player;
  final bool Function() slides;

  double? _before;
  double _initial = 0;
  double _originY = 0;

  void start(double y) {
    if (_before != null) return;
    _before = _player.state.rate;
    _initial = heldPlaybackSpeed(_before!);
    _originY = y;
    value = _initial;
    HapticFeedback.mediumImpact();
    unawaited(_player.setRate(_initial));
  }

  void move(double y) {
    if (_before == null || !slides()) return;
    final speed = slidPlaybackSpeed(_initial, y - _originY);
    if (speed == value) return;
    value = speed;
    HapticFeedback.selectionClick();
    unawaited(_player.setRate(speed));
  }

  void end() {
    final before = _before;
    if (before == null) return;
    _before = null;
    unawaited(_player.setRate(before));
    value = null;
  }
}
