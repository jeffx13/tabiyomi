import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

const Curve _linearOutSlowIn = Cubic(0, 0, 0.2, 1);

const Curve _fastOutLinearIn = Cubic(0.4, 0, 1, 1);

class ShioriPageTransitionsBuilder extends PageTransitionsBuilder {
  const ShioriPageTransitionsBuilder();

  @override
  Duration get transitionDuration => ShioriPageTransition.duration;

  @override
  Duration get reverseTransitionDuration => ShioriPageTransition.duration;

  @override
  DelegatedTransitionBuilder get delegatedTransition => _below;

  static Widget? _below(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    bool allowSnapshotting,
    Widget? child,
  ) => ShioriMotion.reducedOf(context)
      ? null
      : ShioriPageTransition(
          animation: kAlwaysCompleteAnimation,
          secondaryAnimation: secondaryAnimation,
          child: child ?? const SizedBox.shrink(),
        );

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (ShioriMotion.stillOf(context)) return child;
    if (ShioriMotion.reducedOf(context)) {
      return FadeTransition(opacity: animation, child: child);
    }
    return ShioriPageTransition(
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      child: child,
    );
  }
}

class ShioriPageTransition extends StatelessWidget {
  const ShioriPageTransition({
    super.key,
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  static const Duration duration = Duration(milliseconds: 300);

  static const double slideDistance = 30;

  static const double _outgoingShare = 0.35;

  static final _slide = CurveTween(curve: Curves.fastOutSlowIn);
  static final _fadeIn = CurveTween(
    curve: const Interval(_outgoingShare, 1, curve: _linearOutSlowIn),
  );
  static final _fadeOut = Tween<double>(begin: 1, end: 0).chain(
    CurveTween(
      curve: const Interval(0, _outgoingShare, curve: _fastOutLinearIn),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final sign = rtl ? -1.0 : 1.0;
    final enterSlide = animation.drive(_slide);
    final exitSlide = secondaryAnimation.drive(_slide);
    return AnimatedBuilder(
      animation: Listenable.merge([enterSlide, exitSlide]),
      builder: (context, child) => Transform.translate(
        offset: Offset(
          sign * slideDistance * ((1 - enterSlide.value) - exitSlide.value),
          0,
        ),
        child: child,
      ),
      child: FadeTransition(
        opacity: secondaryAnimation.drive(_fadeOut),
        child: FadeTransition(opacity: animation.drive(_fadeIn), child: child),
      ),
    );
  }
}
