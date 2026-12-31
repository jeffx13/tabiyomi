import 'package:mangayomi/modules/widgets/still_while_hidden.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

Page<void> playerPage({
  required LocalKey key,
  required Widget child,
  String? name,
}) => _PlayerPage<void>(
  key: key,
  name: name,
  child: StillWhileHidden(child: child),
);

class _PlayerPage<T> extends MaterialPage<T> {
  const _PlayerPage({required super.child, super.key, super.name});

  @override
  Route<T> createRoute(BuildContext context) => _PlayerRoute<T>(this);
}

class _PlayerRoute<T> extends PageRoute<T>
    with MaterialRouteTransitionMixin<T> {
  _PlayerRoute(_PlayerPage<T> page) : super(settings: page);

  bool _pulled = false;
  AnimationController get _moves => controller!;

  @override
  Widget buildContent(BuildContext context) =>
      (settings as _PlayerPage<T>).child;

  @override
  bool get maintainState => true;

  @override
  bool get popGestureEnabled =>
      _canGo && !isSideways(MediaQuery.sizeOf(subtreeContext!));

  bool get _canGo => super.popGestureEnabled;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => SlideTransition(
    position: Tween(
      begin: const Offset(0, 1),
      end: Offset.zero,
    ).animate(_pulled ? animation : kAlwaysCompleteAnimation),
    child: super.buildTransitions(
      context,
      _pulled ? kAlwaysCompleteAnimation : animation,
      secondaryAnimation,
      child,
    ),
  );

  @override
  DelegatedTransitionBuilder get delegatedTransition => _below;

  Widget? _below(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    bool allowSnapshotting,
    Widget? child,
  ) => _pulled
      ? child
      : super.delegatedTransition?.call(
          context,
          animation,
          secondaryAnimation,
          allowSnapshotting,
          child,
        );
}

class PlayerPull {
  PlayerPull._(this._route)
    : _moves = _route._moves,
      _navigator = _route.navigator!,
      _height = _route.subtreeContext!.size!.height {
    _navigator.didStartUserGesture();
    _route._pulled = true;
  }

  static PlayerPull? start(BuildContext context) => switch (ModalRoute.of(
    context,
  )) {
    final _PlayerRoute<Object?> route when route._canGo => PlayerPull._(route),
    _ => null,
  };

  final _PlayerRoute<Object?> _route;
  final AnimationController _moves;
  final NavigatorState _navigator;
  final double _height;
  double _down = 0;

  static const _far = 1 / 4;

  static const _fast = 700;

  void by(double down) {
    _down += down;
    _moves.value = 1 - _down / _height;
  }

  void end(double velocity) {
    final duration = ShioriMotion.of(_navigator.context, ShioriMotion.enter);
    final fast = velocity.abs() > _fast;
    if (_route.isCurrent && (fast ? velocity > 0 : _down > _height * _far)) {
      _navigator.pop();
      if (_moves.isAnimating) {
        _moves.animateBack(
          0,
          duration: duration,
          curve: ShioriMotion.enterCurve,
        );
      }
    } else {
      _moves.animateTo(1, duration: duration, curve: ShioriMotion.enterCurve);
    }
    if (!_moves.isAnimating) return _rest();
    void rest(AnimationStatus status) {
      _moves.removeStatusListener(rest);
      _rest();
    }

    _moves.addStatusListener(rest);
  }

  void _rest() {
    if (_moves.isCompleted) _route._pulled = false;
    _navigator.didStopUserGesture();
  }

  void drop() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_navigator.mounted) _navigator.didStopUserGesture();
  });
}
