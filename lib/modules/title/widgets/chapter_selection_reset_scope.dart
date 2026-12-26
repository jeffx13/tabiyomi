import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';

/// The router can drop the page mid-build, and ref may be gone
class ChapterSelectionResetScope extends ConsumerWidget {
  const ChapterSelectionResetScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selecting = ref.watch(isLongPressedStateProvider);
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          ref.read(isLongPressedStateProvider.notifier).update(false);
          ref.read(chaptersListStateProvider.notifier).clear();
          return;
        }
        final container = ProviderScope.containerOf(context, listen: false);
        Future(() {
          container.read(isLongPressedStateProvider.notifier).update(false);
          container.read(chaptersListStateProvider.notifier).clear();
        });
      },
      child: child,
    );
  }
}
