import 'dart:math' as math;

import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class OnboardingLayout extends StatelessWidget {
  const OnboardingLayout({
    super.key,
    required this.size,
    required this.bottomInset,
    required this.header,
    required this.controls,
    required this.footer,
    this.typing = false,
  });

  final Size size;

  final double bottomInset;

  final List<Widget> header;

  final List<Widget> Function(double listHeight) controls;

  final List<Widget> footer;

  final bool typing;

  static bool twoColumns(Size size) =>
      size.width > size.height && size.width >= 600;

  @override
  Widget build(BuildContext context) {
    if (!twoColumns(size)) {
      return _footed(
        context,
        _scrolled(
          context,
          [
            ...header,
            const SizedBox(height: ShioriSpace.s32),
            ...controls(size.height < 760 ? 264 : 320),
            if (typing) ...[const SizedBox(height: ShioriSpace.s24), ...footer],
          ],
          top: ShioriSpace.s48,
          edges: const EdgeInsets.symmetric(vertical: ShioriSpace.s8),
          inset: typing ? bottomInset : 0,
          fromTop: true,
        ),
      );
    }
    return Row(
      children: [
        Expanded(child: _scrolled(context, header, top: ShioriSpace.s48)),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => _footed(
              context,
              _scrolled(context, [
                ...controls(
                  math.max(
                    constraints.maxHeight -
                        MediaQuery.paddingOf(context).bottom -
                        168,
                    150,
                  ),
                ),
                if (typing) ...footer,
              ], inset: typing ? bottomInset : 0),
            ),
          ),
        ),
      ],
    );
  }

  Widget _footed(BuildContext context, Widget above) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(child: above),
      if (!typing)
        Padding(
          padding: _sides(context).add(
            EdgeInsets.only(
              top: ShioriSpace.s8,
              bottom: ShioriSpace.s8 + bottomInset,
            ),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: _width),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: footer,
              ),
            ),
          ),
        ),
    ],
  );

  double get _width => isTv ? 620 : 420;

  EdgeInsetsGeometry _sides(BuildContext context) =>
      EdgeInsets.symmetric(horizontal: isTv ? ShioriSpace.s48 : ShioriSpace.s24)
          .add(tvOverscanHorizontalInsets(context));

  Widget _scrolled(
    BuildContext context,
    List<Widget> children, {
    double top = 0,
    EdgeInsets edges = const EdgeInsets.symmetric(vertical: ShioriSpace.s8),
    double inset = 0,
    bool fromTop = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(top: top),
      child: Align(
        alignment: fromTop ? Alignment.topCenter : Alignment.center,
        child: SingleChildScrollView(
          padding: edges
              .add(_sides(context))
              .add(EdgeInsets.only(bottom: inset)),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: _width),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

class OnboardingStepSwitcher extends StatelessWidget {
  const OnboardingStepSwitcher({
    super.key,
    required this.step,
    required this.forward,
    required this.duration,
    required this.child,
  });

  final Object step;
  final bool forward;
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: duration,
    curve: Curves.easeOutCubic,
    alignment: Alignment.topCenter,
    child: AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) {
        final entering = child.key == ValueKey(step);
        final from = forward ? 0.05 : -0.05;
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: Offset(0, entering ? from : -from),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: KeyedSubtree(key: ValueKey(step), child: child),
    ),
  );
}
