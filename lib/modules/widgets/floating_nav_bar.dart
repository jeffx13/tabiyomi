import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/widgets/nav_item.dart';
import 'package:mangayomi/providers/tab_bar_style_provider.dart';
import 'package:shiori/shiori.dart';

class FloatingNavBar extends StatefulWidget {
  const FloatingNavBar({
    super.key,
    required this.destinations,
    required this.currentIndex,
    required this.onSelected,
    this.shrink = 0,
    this.onWake,
  });

  final List<NavigationDestination> destinations;
  final int currentIndex;
  final ValueChanged<int> onSelected;

  final double shrink;

  final VoidCallback? onWake;

  static const _pillInset = 5.0;

  static const _slotInset = 1.5;

  static const _shrinkScale = 0.14;

  static const _speedStretch = 0.9;
  static const _maxSpeedStretch = 24.0;

  static const _dragZoom = 1.035;
  static const _pillZoom = 1.04;

  static const _barGive = 0.05;

  @override
  State<FloatingNavBar> createState() => _FloatingNavBarState();
}

class _FloatingNavBarState extends State<FloatingNavBar> {
  double? _dragX;

  double _stretch = 0;

  double _edgePush = 0;

  bool _tapped = false;
  Timer? _tapTimer;

  bool _catchingUp = false;
  Timer? _catchUpTimer;

  /// Routing takes a few frames, without this the pill springs back
  int? _droppedIndex;

  double _width = 0;
  bool _rtl = false;

  int get _count => widget.destinations.length;
  int get _resting => _droppedIndex ?? widget.currentIndex;

  static const _pad = FloatingNavBar._pillInset - FloatingNavBar._slotInset;
  double get _slot => (_width - _pad * 2) / _count;
  double get _pillWidth => _slot - FloatingNavBar._slotInset * 2;

  double _centreOf(int i) =>
      _pad + _slot * (_rtl ? _count - 1 - i : i) + _slot / 2;

  int _slotAt(double x) {
    final at = ((x - _pad) / _slot).floor().clamp(0, _count - 1);
    return _rtl ? _count - 1 - at : at;
  }

  (double, double) _pillEdges() {
    final dragX = _dragX;
    if (dragX == null) {
      final centre = _centreOf(_resting);
      return (centre - _pillWidth / 2, centre + _pillWidth / 2);
    }
    const inset = FloatingNavBar._pillInset;
    final width = math.min(_pillWidth + _stretch, _width - inset * 2);
    final centre = _held(dragX, width);
    return (centre - width / 2, centre + width / 2);
  }

  double _held(double centre, double width) {
    final lo = FloatingNavBar._pillInset + width / 2;
    final hi = _width - lo;
    return centre.clamp(math.min(lo, hi), math.max(lo, hi));
  }

  @override
  void didUpdateWidget(FloatingNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentIndex == _droppedIndex) _droppedIndex = null;
    if (widget.currentIndex != oldWidget.currentIndex) {
      // onWake rebuilds the parent, which is building
      final onWake = widget.onWake;
      if (onWake != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => onWake());
      }
    }
  }

  @override
  void dispose() {
    _catchUpTimer?.cancel();
    _tapTimer?.cancel();
    super.dispose();
  }

  void _tap(int index) {
    _tapTimer?.cancel();
    setState(() => _tapped = true);
    _tapTimer = Timer(ShioriMotion.standard, () {
      if (mounted) setState(() => _tapped = false);
    });
    widget.onSelected(index);
  }

  void _startDrag(double x) {
    _catchUpTimer?.cancel();
    _tapTimer?.cancel();
    final travels = (x - _centreOf(_resting)).abs() > _pillWidth / 2;
    setState(() {
      _dragX = x;
      _stretch = 0;
      _edgePush = 0;
      _tapped = false;
      _catchingUp = travels;
    });
    if (!travels) return;
    _catchUpTimer = Timer(ShioriMotion.standard, () {
      if (mounted) setState(() => _catchingUp = false);
    });
  }

  void _updateDrag(double x) => setState(() {
    final travelled = (x - _dragX!).abs() * FloatingNavBar._speedStretch;
    _stretch = (_stretch * 0.6 + travelled * 0.4).clamp(
      0.0,
      FloatingNavBar._maxSpeedStretch,
    );
    _dragX = x;
    _edgePush = ((x - _held(x, _pillWidth + _stretch)) / 60).clamp(-1.0, 1.0);
  });

  void _endDrag() {
    final target = _slotAt(_dragX!);
    final changing = target != widget.currentIndex;
    _release(dropped: changing ? target : null);
    if (changing) widget.onSelected(target);
  }

  void _release({int? dropped}) {
    _catchUpTimer?.cancel();
    setState(() {
      _dragX = null;
      _stretch = 0;
      _edgePush = 0;
      _catchingUp = false;
      _droppedIndex = dropped;
    });
  }

  @override
  Widget build(BuildContext context) {
    final gap = tabCapsuleGap(context);
    final height = tabBarHeight(context, TabBarStyle.glass) - gap;
    final lifted = _dragX != null || _tapped;
    _rtl = Directionality.of(context) == TextDirection.rtl;
    return Padding(
      padding: EdgeInsets.fromLTRB(tabCapsuleMargin, 0, tabCapsuleMargin, gap),
      child: Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: tabCapsuleMaxWidth),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: widget.shrink.clamp(0.0, 1.0)),
            duration: ShioriMotion.of(
              context,
              widget.shrink > 0 ? ShioriMotion.exitSlow : ShioriMotion.standard,
            ),
            curve: Curves.easeOutQuart,
            // With filterQuality the glass blurs its own layer
            builder: (context, shrink, child) => Transform.scale(
              scale: 1 - shrink * FloatingNavBar._shrinkScale,
              alignment: Alignment.bottomCenter,
              child: child,
            ),
            child: AnimatedScale(
              duration: ShioriMotion.of(context, ShioriMotion.standard),
              curve: Curves.easeOutCubic,
              scale: lifted ? FloatingNavBar._dragZoom : 1,
              alignment: Alignment.bottomCenter,
              child: Transform.scale(
                scaleX: 1 + _edgePush.abs() * FloatingNavBar._barGive,
                alignment: _edgePush < 0
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: ShioriGlass(
                  radius: ShioriShape.pill,
                  child: SizedBox(
                    width: double.infinity,
                    height: height,
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: tabNameMaxScale,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          _width = constraints.maxWidth;
                          return _slots(
                            context,
                            tabNameScaler(
                              context,
                              widget.destinations,
                              constraints.maxWidth - 2 * _pad,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _slots(BuildContext context, TextScaler nameScaler) {
    final dragging = _dragX != null;
    final (left, right) = _pillEdges();
    final duration = ShioriMotion.of(context, ShioriMotion.standard);
    return Listener(
      // A raw Listener doesn't steal the drag
      onPointerDown: (_) => widget.onWake?.call(),
      behavior: HitTestBehavior.translucent,
      child: GestureDetector(
        onHorizontalDragStart: (d) => _startDrag(d.localPosition.dx),
        onHorizontalDragUpdate: (d) => _updateDrag(d.localPosition.dx),
        onHorizontalDragEnd: (_) => _endDrag(),
        onHorizontalDragCancel: _release,
        child: Stack(
          children: [
            AnimatedPositioned(
              duration: dragging && !_catchingUp ? Duration.zero : duration,
              curve: Curves.easeOutCubic,
              left: left,
              width: right - left,
              top: FloatingNavBar._pillInset,
              bottom: FloatingNavBar._pillInset,
              child: AnimatedScale(
                duration: duration,
                curve: Curves.easeOutCubic,
                scale: dragging || _tapped ? FloatingNavBar._pillZoom : 1,
                child: AnimatedContainer(
                  duration: duration,
                  decoration: ShapeDecoration(
                    color: context.shiori.color.chosen,
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: Material(
                type: MaterialType.transparency,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: _pad),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, destination)
                          in widget.destinations.indexed)
                        Expanded(
                          child: NavItem(
                            destination: destination,
                            selected: i == _resting,
                            index: i,
                            count: _count,
                            onGlass: true,
                            nameScaler: nameScaler,
                            onTap: () => _tap(i),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
