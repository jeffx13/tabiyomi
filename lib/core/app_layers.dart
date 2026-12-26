import 'package:flutter/widgets.dart';

/// Moving the router in the tree rebuilds it and loses every page's state
class AppLayers extends StatelessWidget {
  const AppLayers({
    super.key,
    required this.app,
    this.outOfSight = const SizedBox.shrink(),
    this.covers = const [],
    this.appInert = false,
  });

  final Widget app;

  final Widget outOfSight;

  final bool appInert;

  final List<Widget> covers;

  @override
  Widget build(BuildContext context) {
    assert(
      covers.every((cover) => cover.key != null),
      'Every cover needs a key',
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        outOfSight,
        KeyedSubtree(
          key: const ValueKey(AppLayers),
          child: ExcludeFocus(
            excluding: appInert,
            child: ExcludeSemantics(excluding: appInert, child: app),
          ),
        ),
        ...covers,
      ],
    );
  }
}
