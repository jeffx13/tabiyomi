import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

class OverVideo extends StatefulWidget {
  const OverVideo({super.key, required this.child, this.busy});

  final Widget child;

  final bool Function()? busy;

  static final _shown = <_OverVideoState>[];

  static bool get keepsRemote =>
      _shown.any((state) => state.widget.busy == null && state._scope.hasFocus);

  static bool takeRemote() => _shown.reversed.any((state) => state._take());

  @override
  State<OverVideo> createState() => _OverVideoState();
}

class _OverVideoState extends State<OverVideo> {
  final _scope = FocusScopeNode(debugLabel: 'overVideo');

  @override
  void initState() {
    super.initState();
    if (!isTv) return;
    OverVideo._shown.add(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !(widget.busy?.call() ?? false)) _take();
    });
  }

  bool _take() {
    if (_scope.hasFocus) return true;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    final first = _scope.traversalDescendants.firstOrNull;
    first?.requestFocus();
    return first != null;
  }

  @override
  void dispose() {
    OverVideo._shown.remove(this);
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FocusScope(node: _scope, child: widget.child);
}
