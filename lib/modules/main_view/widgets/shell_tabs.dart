import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/main_view/current_kind.dart';
import 'package:mangayomi/utils/platform_utils.dart';

/// TV keeps one tab, each kept one holds ~14 MB of pictures
class ShellTabs extends ConsumerWidget {
  const ShellTabs({super.key, required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(currentKindProvider);
    if (isTv) return children[index];
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final (i, child) in children.indexed)
          _Tab(shown: i == index, child: child),
      ],
    );
  }
}

class _Tab extends StatefulWidget {
  const _Tab({required this.shown, required this.child});

  final bool shown;
  final Widget child;

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  final _within = FocusNode(canRequestFocus: false, skipTraversal: true);

  @override
  void didUpdateWidget(_Tab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.shown && _within.hasFocus) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  @override
  void dispose() {
    _within.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Offstage(
    offstage: !widget.shown,
    child: TickerMode(
      enabled: widget.shown,
      child: Focus(
        focusNode: _within,
        includeSemantics: false,
        descendantsAreFocusable: widget.shown,
        child: widget.child,
      ),
    ),
  );
}
