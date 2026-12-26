import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class PadlockButton extends StatelessWidget {
  const PadlockButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.closed = kAlwaysCompleteAnimation,
  });

  static const double side = 44;

  final String label;

  final Animation<double> closed;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: ScaleTransition(
        scale: closed.drive(_Pressed()),
        child: Material(
          color: ShioriScrim.tile,
          // shiori: the card radius makes a square this small look round
          borderRadius: BorderRadius.circular(9),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            onTap: () {
              HapticFeedback.lightImpact();
              onPressed();
            },
            child: SizedBox.square(
              dimension: side,
              child: Center(
                child: CustomPaint(
                  size: const Size.square(_Padlock.grid),
                  painter: _Padlock(closed),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Pressed extends Animatable<double> {
  @override
  double transform(double t) => 1 - 0.14 * math.sin(math.pi * t);
}

class _Padlock extends CustomPainter {
  _Padlock(this.closed) : super(repaint: closed);

  static const double grid = 24;

  final Animation<double> closed;

  @override
  void paint(Canvas canvas, Size size) {
    final lift = 3.5 * (1 - closed.value);
    final line = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas
      ..scale(size.width / grid)
      ..translate(0, (1 + lift) / 2)
      ..drawRRect(RRect.fromLTRBR(5, 9, 19, 21, const Radius.circular(1)), line)
      ..drawCircle(const Offset(12, 15), 2, Paint()..color = Colors.white)
      ..drawPath(
        Path()
          ..moveTo(8, 8 - lift)
          ..lineTo(8, 6 - lift)
          ..arcToPoint(Offset(16, 6 - lift), radius: const Radius.circular(4))
          ..lineTo(16, 8),
        line,
      );
  }

  @override
  bool shouldRepaint(_Padlock old) => old.closed != closed;
}
