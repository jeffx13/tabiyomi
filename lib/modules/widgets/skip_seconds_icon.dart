import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class SkipSecondsIcon extends StatelessWidget {
  const SkipSecondsIcon({
    super.key,
    required this.seconds,
    required this.forward,
    this.turns,
  });

  final int seconds;
  final bool forward;

  final ValueListenable<int>? turns;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final size = theme.size!;
    final arrow = Icon(
      forward ? Symbols.rotate_right_rounded : Symbols.rotate_left_rounded,
      textDirection: TextDirection.ltr,
    );
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (turns case final turns?)
            _Turning(turns: turns, forward: forward, child: arrow)
          else
            arrow,
          Padding(
            padding: EdgeInsets.only(top: size / 24),
            child: Text(
              '$seconds',
              maxLines: 1,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: theme.color,
                shadows: theme.shadows,
                fontSize: size * (seconds > 99 ? 6 : 7.5) / 24,
                fontWeight: FontWeight.w700,
                height: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Turning extends StatefulWidget {
  const _Turning({
    required this.turns,
    required this.forward,
    required this.child,
  });

  final ValueListenable<int> turns;
  final bool forward;
  final Widget child;

  @override
  State<_Turning> createState() => _TurningState();
}

class _TurningState extends State<_Turning>
    with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(
    vsync: this,
    duration: ShioriMotion.exitSlow,
  );
  late final _angle = _turn.drive(
    Tween<double>(
      begin: 0,
      end: widget.forward ? 1 : -1,
    ).chain(CurveTween(curve: ShioriMotion.standardCurve)),
  );

  @override
  void initState() {
    super.initState();
    widget.turns.addListener(_start);
  }

  @override
  void didUpdateWidget(_Turning old) {
    super.didUpdateWidget(old);
    if (old.turns == widget.turns) return;
    old.turns.removeListener(_start);
    widget.turns.addListener(_start);
  }

  @override
  void dispose() {
    widget.turns.removeListener(_start);
    _turn.dispose();
    super.dispose();
  }

  void _start() {
    if (!ShioriMotion.reducedOf(context)) _turn.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) =>
      RotationTransition(turns: _angle, child: widget.child);
}
