import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

class OverVideo extends StatefulWidget {
  const OverVideo({super.key, required this.child, this.waits = false});

  final Widget child;

  final bool waits;

  static final _shown = <_OverVideoState>[];

  static bool controlsShow = false;

  static bool get keepsRemote =>
      _shown.any((state) => !state.widget.waits && state._scope.hasFocus);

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
      if (mounted && !(widget.waits && OverVideo.controlsShow)) _take();
    });
  }

  bool _take() {
    if (_scope.hasFocus) return true;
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
