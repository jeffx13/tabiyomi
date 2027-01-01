import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/widgets/bottom_select_bar.dart';
import 'package:mangayomi/modules/widgets/finger_drag.dart';
import 'package:mangayomi/modules/widgets/still_while_hidden.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

typedef KindTab = PagerTab<ItemType>;

typedef PagerTab<K> = ({K kind, Object tab});

enum KindTurning { round, withinKind, off }

class KindPagerPosition<K extends Object> extends ChangeNotifier {
  KindPagerPosition(this._here);

  PagerTab<K> _here;
  PagerTab<K>? _beside;
  double _moved = 0;

  ValueChanged<PointerEvent>? _onFinger;

  double shareOf(K kind) {
    final gone = _beside == null ? 0.0 : _moved.abs().clamp(0.0, 1.0);
    return (_here.kind == kind ? 1 - gone : 0) +
        (_beside?.kind == kind ? gone : 0);
  }

  void _set(PagerTab<K> here, PagerTab<K>? beside, double moved) {
    if (_here == here && _beside == beside && _moved == moved) return;
    _here = here;
    _beside = beside;
    _moved = moved;
    notifyListeners();
  }
}

class TurnsKinds extends StatelessWidget implements PreferredSizeWidget {
  const TurnsKinds({super.key, required this.position, required this.child});

  final KindPagerPosition position;
  final Widget child;

  @override
  Size get preferredSize => switch (child) {
    PreferredSizeWidget(:final preferredSize) => preferredSize,
    _ => Size.zero,
  };

  @override
  Widget build(BuildContext context) {
    void tell(PointerEvent event) => position._onFinger?.call(event);
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: tell,
      onPointerPanZoomStart: tell,
      onPointerMove: tell,
      child: child,
    );
  }
}

class KindPager<K extends Object> extends StatefulWidget {
  const KindPager({
    super.key,
    required this.position,
    required this.tabs,
    required this.shown,
    required this.tabOf,
    required this.onTurned,
    required this.words,
    this.after,
    this.above,
    required this.page,
    this.given,
    this.ahead,
    this.turning = KindTurning.round,
    this.keep = 9,
  });

  final KindPagerPosition<K> position;

  final Map<K, List<Object>> tabs;

  final PagerTab<K> shown;

  final Object Function(K kind) tabOf;

  final ValueChanged<PagerTab<K>> onTurned;

  final List<Widget>? Function(K kind) words;

  final Widget Function(K kind)? after;

  final Widget Function(K kind)? above;
  final Widget Function(PagerTab<K> page) page;

  final Object? Function(PagerTab<K> page)? given;

  final bool Function(PagerTab<K> page)? ahead;
  final KindTurning turning;

  final int keep;

  @override
  State<KindPager<K>> createState() => _KindPagerState<K>();
}

class _KindPagerState<K extends Object> extends State<KindPager<K>>
    with TickerProviderStateMixin {
  late PagerTab<K> _here = widget.shown;

  PagerTab<K>? _beside;

  late final _moved = AnimationController.unbounded(vsync: this)
    ..addListener(_follow)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) _rest();
    });

  final _pages = <PagerTab<K>, ({Object? given, Widget child})>{};

  final _awake = <PagerTab<K>>{};
  final _tabs = <K, TabController>{};

  final _aside = ScrollController();

  late final _oneFinger = _OneFinger(atEdge: _atEdge, debugOwner: this);
  late final _drags = [_oneFinger, _TwoFingers(debugOwner: this)];

  Timer? _ahead;
  bool _dragging = false;

  bool _byKind = false;

  bool get _inSight => TickerMode.valuesOf(context).enabled;

  @override
  void initState() {
    super.initState();
    widget.position._onFinger = _onFingerOver;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _drags.forEach(_wire);
    if (_inSight) {
      _lookAhead();
    } else {
      _awake.clear();
    }
  }

  @override
  void didUpdateWidget(KindPager<K> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.position != oldWidget.position) {
      oldWidget.position._onFinger = null;
      widget.position._onFinger = _onFingerOver;
    }
    if (widget.shown != oldWidget.shown && widget.shown != _here) {
      _go(widget.shown);
    } else {
      _point(_here, slide: false);
    }
    _lookAhead();
  }

  @override
  void dispose() {
    _ahead?.cancel();
    if (widget.position._onFinger == _onFingerOver) {
      widget.position._onFinger = null;
    }
    for (final drag in _drags) {
      drag.dispose();
    }
    _moved.dispose();
    _aside.dispose();
    for (final tabs in _tabs.values) {
      tabs.dispose();
    }
    super.dispose();
  }

  List<PagerTab<K>> get _line => [
    for (final MapEntry(key: kind, value: tabs) in widget.tabs.entries)
      for (final tab in tabs) (kind: kind, tab: tab),
  ];

  PagerTab<K>? _next(int way, {required bool kind}) {
    final round = widget.turning == KindTurning.round;
    final line = switch (widget.turning) {
      KindTurning.off => <PagerTab<K>>[],
      KindTurning.withinKind => [
        if (!kind)
          for (final page in _line)
            if (page.kind == _here.kind) page,
      ],
      KindTurning.round when kind => [
        for (final other in widget.tabs.keys)
          other == _here.kind ? _here : (kind: other, tab: widget.tabOf(other)),
      ],
      KindTurning.round => _line,
    };
    final at = line.indexOf(_here);
    if (at == -1) return null;
    final next = round ? (at + way) % line.length : at + way;
    if (next < 0 || next >= line.length || next == at) return null;
    final to = line[next].kind;
    return to == _here.kind ? line[next] : (kind: to, tab: widget.tabOf(to));
  }

  Set<PagerTab<K>> get _neighbors {
    final tabs = widget.tabs[_here.kind] ?? const [];
    return {
      ?_next(1, kind: false),
      ?_next(-1, kind: false),
      ?_next(1, kind: true),
      ?_next(-1, kind: true),
      if (tabs.length <= 4)
        for (final tab in tabs) (kind: _here.kind, tab: tab),
    };
  }

  int _indexOf(PagerTab<K> page) =>
      (widget.tabs[page.kind] ?? const []).indexOf(page.tab);

  void _follow() {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _follow();
      });
      return;
    }
    widget.position._set(_here, _beside, _moved.value);
    final beside = _beside;
    final tabs = _tabs[_here.kind];
    if (beside == null || beside.kind != _here.kind || tabs == null) return;
    final way = _indexOf(beside) - _indexOf(_here);
    if (way.abs() == 1 && !tabs.indexIsChanging) {
      tabs.offset = way * _moved.value.abs().clamp(0.0, 1.0);
    }
  }

  void _point(PagerTab<K> page, {required bool slide}) {
    final tabs = _tabs[page.kind];
    final index = _indexOf(page);
    if (tabs == null || index < 0 || index >= tabs.length) return;
    if (slide) {
      tabs.animateTo(index);
    } else if (tabs.index != index) {
      tabs.index = index;
    }
  }

  void _go(PagerTab<K> to) {
    final from = _here;
    final line = _line;
    final way = line.indexOf(to) > line.indexOf(from) ? 1 : -1;
    final slides =
        line.contains(from) && _inSight && !ShioriMotion.reducedOf(context);
    _dragging = false;
    _here = to;
    _beside = slides ? from : null;
    _point(to, slide: slides && to.kind == from.kind);
    _moved.value = slides ? -way.toDouble() : 0;
    if (slides) {
      unawaited(
        _moved.animateTo(
          0,
          duration: ShioriMotion.enter,
          curve: ShioriMotion.standardCurve,
        ),
      );
    }
  }

  void _rest() {
    if (_beside != null) setState(() => _beside = null);
    _lookAhead();
  }

  void _lookAhead() {
    _ahead?.cancel();
    _ahead = Timer(ShioriMotion.enter, () {
      if (_beside != null || !_inSight) return;
      for (final page in _neighbors) {
        final built = _pages.containsKey(page);
        if (built
            ? _awake.contains(page)
            : !(widget.ahead?.call(page) ?? false)) {
          continue;
        }
        setState(() {
          if (!built) _build(page);
          _awake.add(page);
        });
        return _lookAhead();
      }
    });
  }

  void _build(PagerTab<K> page) {
    final given = widget.given?.call(page);
    final built = _pages.remove(page);
    _pages[page] = built != null && widget.given != null && built.given == given
        ? built
        : (given: given, child: widget.page(page));
  }

  double _widths(double pixels) {
    final way = Directionality.of(context) == TextDirection.rtl ? 1 : -1;
    return way * pixels / context.size!.width;
  }

  void _onStart({required bool kind}) {
    _moved.stop();
    _dragging = true;
    _byKind = kind;
  }

  void _onUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    var moved = (_moved.value + _widths(details.primaryDelta!)).clamp(
      -1.0,
      1.0,
    );
    if (_beside == null || moved.sign != _moved.value.sign) {
      final beside = moved == 0
          ? null
          : _next(moved > 0 ? 1 : -1, kind: _byKind);
      if (beside == null) {
        moved = 0;
      } else if (beside.kind != _here.kind) {
        _point(beside, slide: false);
      }
      setState(() => _beside = beside);
    }
    _moved.value = moved;
  }

  void _onEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final beside = _beside;
    if (beside == null) return _lookAhead();
    final speed = _widths(details.primaryVelocity ?? 0);
    final way = _moved.value.sign;
    if ((_moved.value + speed.sign / 2) * way >= 0.5) {
      final from = _here;
      setState(() {
        _here = beside;
        _beside = from;
      });
      final apart = (_indexOf(from) - _indexOf(beside)).abs() > 1;
      _point(beside, slide: from.kind == beside.kind && apart);
      _moved.value -= way;
      widget.onTurned(beside);
    }
    _settle(speed);
  }

  void _settle([double speed = 0]) {
    final pixel =
        1 / MediaQuery.devicePixelRatioOf(context) / context.size!.width;
    unawaited(
      _moved.animateWith(
        ScrollSpringSimulation(
          const ScrollPhysics().spring,
          _moved.value,
          0,
          speed,
          tolerance: Tolerance(distance: pixel, velocity: pixel * 20),
        ),
      ),
    );
  }

  bool _atEdge(Offset finger) {
    final x = (context.findRenderObject()! as RenderBox)
        .globalToLocal(finger)
        .dx;
    return x < pageEdge || x > context.size!.width - pageEdge;
  }

  void _onFinger(PointerEvent event, {bool over = false}) {
    _oneFinger.over = over;
    for (final drag in _drags) {
      if (event is PointerMoveEvent) {
        drag.foresee(event);
      } else if (widget.turning == KindTurning.off) {
        continue;
      } else if (event is PointerDownEvent) {
        drag.addPointer(event);
      } else if (event is PointerPanZoomStartEvent) {
        drag.addPointerPanZoom(event);
      }
    }
  }

  void _onFingerOver(PointerEvent event) => _onFinger(event, over: true);

  void _wire(_PageDrag drag) {
    final behavior = ScrollConfiguration.of(context);
    drag
      ..onDown = ((_) => _moved.stop())
      ..onStart = ((_) => _onStart(kind: drag is! _OneFinger || drag.turnsKind))
      ..onUpdate = _onUpdate
      ..onEnd = _onEnd
      ..onCancel = (() {
        if (!_dragging && _beside != null) _settle();
      })
      ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
      ..multitouchDragStrategy = behavior.getMultitouchDragStrategy(context)
      ..velocityTrackerBuilder = behavior.velocityTrackerBuilder(context);
  }

  TabController _tabsOf(K kind) {
    final count = widget.tabs[kind]!.length;
    final kept = _tabs[kind];
    if (kept != null && kept.length == count) return kept;
    if (kept != null) {
      // Dispose after the frame: the last paint still uses it
      WidgetsBinding.instance.addPostFrameCallback((_) => kept.dispose());
    }
    final page = [_here, ?_beside].where((p) => p.kind == kind).firstOrNull;
    return _tabs[kind] = TabController(
      length: count,
      initialIndex: page == null ? 0 : _indexOf(page).clamp(0, count - 1),
      animationDuration: ShioriMotion.of(context, ShioriMotion.enter),
      vsync: this,
    );
  }

  Widget _row(K kind) {
    final words = widget.words(kind);
    if (words == null) return const SizedBox.shrink();
    final after = widget.after;
    Widget row = ShioriTabBar(
      controller: _tabsOf(kind),
      onTap: (i) {
        final to = (kind: kind, tab: widget.tabs[kind]![i]);
        if (to == _here) return;
        setState(() => _go(to));
        widget.onTurned(to);
      },
      tabs: words,
    );
    if (after != null) {
      row = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: IntrinsicWidth(child: row)),
          after(kind),
        ],
      );
    }
    return OffWhileSelecting(
      selecting: widget.turning == KindTurning.off,
      child: Align(alignment: AlignmentDirectional.centerStart, child: row),
    );
  }

  Widget _under(
    K kind, {
    required bool shown,
    required bool awake,
    required Widget child,
  }) {
    final above = widget.above;
    if (above == null) return child;
    return NestedScrollView(
      controller: shown ? null : _aside,
      headerSliverBuilder: (_, _) => [
        SliverToBoxAdapter(
          child: MetaData(
            metaData: _above,
            behavior: HitTestBehavior.opaque,
            child: _Kept(shown: shown, awake: awake, child: above(kind)),
          ),
        ),
      ],
      body: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final here = _here, beside = _beside;
    for (final page in [?beside, here]) {
      _build(page);
    }
    final near = {here, ?beside, ..._neighbors};
    _awake
      ..addAll([here, ?beside])
      ..retainAll(near);
    _pages.removeWhere((page, _) => !widget.tabs.containsKey(page.kind));
    for (final page in _pages.keys.toList()) {
      if (_pages.length <= widget.keep) break;
      if (!near.contains(page)) _pages.remove(page);
    }
    final crosses = beside != null && beside.kind != here.kind;
    final side = _moved.value < 0 ? -1 : 1;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onFinger,
      onPointerPanZoomStart: _onFinger,
      onPointerMove: _onFinger,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            for (final kind in widget.tabs.keys)
              if (_pages.keys.any((page) => page.kind == kind))
                _Place(
                  key: ValueKey(kind),
                  moved: crosses ? _moved : null,
                  side: side,
                  beside: kind != here.kind,
                  inSight: kind == here.kind || kind == beside?.kind,
                  child: _under(
                    kind,
                    shown: kind == here.kind,
                    awake: _awake.any((page) => page.kind == kind),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _row(kind),
                        Expanded(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              for (final MapEntry(key: page, value: built)
                                  in _pages.entries)
                                if (page.kind == kind)
                                  _Place(
                                    key: ValueKey(page.tab),
                                    moved: crosses ? null : _moved,
                                    side: side,
                                    beside: page != here,
                                    inSight: page == here || page == beside,
                                    child: _Kept(
                                      shown: page == here,
                                      awake: _awake.contains(page),
                                      child: built.child,
                                    ),
                                  ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

const _above = Object();

abstract class _PageDrag extends FingerDrag {
  _PageDrag({super.debugOwner, super.supportedDevices});

  Offset _moved = Offset.zero;

  bool takesFirst(Offset by);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (fingers == 0) _moved = Offset.zero;
    super.addAllowedPointer(event);
  }

  void foresee(PointerMoveEvent event) {
    if (!tracks(event.pointer)) return;
    _moved += event.delta;
    final across = _moved.dx.abs();
    if (across > computeHitSlop(event.kind, gestureSettings) &&
        across > _moved.dy.abs() &&
        takesFirst(_moved)) {
      resolve(GestureDisposition.accepted);
    }
  }
}

class _OneFinger extends _PageDrag {
  _OneFinger({required this.atEdge, super.debugOwner})
    : super(
        supportedDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.trackpad,
        },
      );

  final bool Function(Offset finger) atEdge;

  bool over = false;

  bool turnsKind = false;

  var _lists = const <ScrollPosition>[];
  bool _fromEdge = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _landOn(event);
    super.addAllowedPointer(event);
  }

  @override
  void addAllowedPointerPanZoom(PointerPanZoomStartEvent event) {
    _landOn(event);
    super.addAllowedPointerPanZoom(event);
  }

  void _landOn(PointerEvent event) {
    final under = HitTestResult();
    WidgetsBinding.instance.hitTestInView(under, event.position, event.viewId);
    _lists = [
      for (final HitTestEntry(:target) in under.path)
        if (target case RenderMetaData(metaData: final ScrollController list)
            when list.positions.length == 1)
          list.position,
    ];
    turnsKind =
        over ||
        under.path.any(
          (entry) => switch (entry.target) {
            RenderMetaData(:final metaData) => identical(metaData, _above),
            _ => false,
          },
        );
    _fromEdge = atEdge(event.position);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _lists = const [];
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      fingers < 2 &&
      super.hasSufficientGlobalDistanceToAccept(
        pointerDeviceKind,
        deviceTouchSlop,
      );

  @override
  bool takesFirst(Offset by) =>
      fingers == 1 &&
      _lists.isNotEmpty &&
      !_lists.any((list) => _keeps(list, by.dx));

  bool _keeps(ScrollPosition list, double by) {
    if (_fromEdge && list is! PageMetrics) return false;
    return (list.axisDirection == AxisDirection.right) == by < 0
        ? list.extentAfter > 1
        : list.extentBefore > 1;
  }
}

class _TwoFingers extends _PageDrag {
  _TwoFingers({super.debugOwner})
    : super(supportedDevices: const {PointerDeviceKind.touch});

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      fingers > 1 &&
      super.hasSufficientGlobalDistanceToAccept(
        pointerDeviceKind,
        deviceTouchSlop,
      );

  @override
  bool takesFirst(Offset by) => fingers > 1;
}

class _Place extends StatelessWidget {
  const _Place({
    super.key,
    required this.moved,
    required this.side,
    required this.beside,
    required this.inSight,
    required this.child,
  });

  final Animation<double>? moved;

  final int side;
  final bool beside;
  final bool inSight;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final way = Directionality.of(context) == TextDirection.rtl ? -side : side;
    final moved = this.moved;
    return Offstage(
      offstage: !inSight,
      child: AnimatedBuilder(
        animation: moved ?? kAlwaysDismissedAnimation,
        builder: (context, child) {
          final gone = moved == null
              ? 0.0
              : (moved.value * side).clamp(0.0, 1.0);
          return FractionalTranslation(
            translation: moved == null
                ? Offset.zero
                : Offset(way * (beside ? 1 - gone : -gone), 0),
            child: child,
          );
        },
        child: RepaintBoundary(child: child),
      ),
    );
  }
}

class _Kept extends StatefulWidget {
  const _Kept({required this.shown, required this.awake, required this.child});

  final bool shown;
  final bool awake;
  final Widget child;

  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> {
  final _aside = _Aside();

  @override
  void dispose() {
    _aside.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = _aside.like = PrimaryScrollController.maybeOf(context);
    return TickerMode(
      enabled: widget.awake,
      // Only the visible page gets Heroes, a title can be on two pages
      child: HeroMode(
        enabled: widget.shown,
        child: ExcludeFocus(
          excluding: !widget.shown,
          // NestedScrollView accepts a list that has a size only during layout
          child: LayoutBuilder(
            builder: (_, _) => PrimaryScrollController(
              controller: (widget.shown ? primary : null) ?? _aside,
              child: StillWhileHidden(child: widget.child),
            ),
          ),
        ),
      ),
    );
  }
}

class _Aside extends ScrollController {
  /// NestedScrollView only takes positions its own controller made
  ScrollController? like;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) =>
      like?.createScrollPosition(physics, context, oldPosition) ??
      super.createScrollPosition(physics, context, oldPosition);
}
