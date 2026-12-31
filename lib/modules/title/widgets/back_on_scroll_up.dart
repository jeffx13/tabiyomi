import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class BackOnScrollUp extends StatefulWidget {
  const BackOnScrollUp({
    super.key,
    required this.scroll,
    required this.own,
    required this.tools,
    required this.child,
  });

  final ScrollController scroll;

  final GlobalKey own;
  final WidgetBuilder tools;
  final Widget child;

  @override
  State<BackOnScrollUp> createState() => BackOnScrollUpState();
}

class BackOnScrollUpState extends State<BackOnScrollUp>
    with SingleTickerProviderStateMixin {
  late final _there = AnimationController(
    vsync: this,
    duration: ShioriMotion.standard,
  );
  final _tools = GlobalKey();

  double get covered => switch (_there.status) {
    AnimationStatus.forward ||
    AnimationStatus.completed => _tools.currentContext?.size?.height ?? 0,
    _ => 0,
  };

  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(_follow);
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_follow);
    _there.dispose();
    super.dispose();
  }

  bool get _passed {
    if (!widget.scroll.hasClients) return false;
    final own = widget.own.currentContext?.findRenderObject();
    if (own == null) return widget.scroll.offset > 0;
    return widget.scroll.offset >
        RenderAbstractViewport.of(own).getOffsetToReveal(own, 0).offset;
  }

  void _follow() {
    if (_there.value > 0 && !_passed) _there.value = 0;
  }

  bool _onTurn(UserScrollNotification turn) {
    if (turn.depth > 0) return false;
    switch (turn.direction) {
      case ScrollDirection.forward:
        if (_passed) _there.forward();
      case ScrollDirection.reverse:
        _there.reverse();
      case ScrollDirection.idle:
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: Stack(
      children: [
        NotificationListener<UserScrollNotification>(
          onNotification: _onTurn,
          child: widget.child,
        ),
        AnimatedBuilder(
          animation: _there,
          child: Material(
            key: _tools,
            color: context.shiori.color.ink0,
            child: Builder(builder: widget.tools),
          ),
          builder: (context, tools) => _there.isDismissed
              ? const SizedBox.shrink()
              : FractionalTranslation(
                  translation: Offset(
                    0,
                    ShioriMotion.standardCurve.transform(_there.value) - 1,
                  ),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: context.shiori.color.hairline,
                        ),
                      ),
                    ),
                    child: tools,
                  ),
                ),
        ),
      ],
    ),
  );
}
