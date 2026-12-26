import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/utils/connectivity.dart';

class RetryWhenOnline extends StatefulWidget {
  const RetryWhenOnline({
    super.key,
    required this.onRetry,
    required this.child,
  });

  final VoidCallback onRetry;
  final Widget child;

  @override
  State<RetryWhenOnline> createState() => _RetryWhenOnlineState();
}

class _RetryWhenOnlineState extends State<RetryWhenOnline> {
  late final VoidCallback _callOff;

  @override
  void initState() {
    super.initState();
    _callOff = retryWhenOnline(() => widget.onRetry());
  }

  @override
  void dispose() {
    _callOff();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
