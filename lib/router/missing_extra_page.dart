import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

Widget routeChild<T>({
  required String route,
  required Widget Function(T extra) builder,
  required Object? extra,
}) => extra is T
    ? builder(extra)
    : MissingExtraPage(route: route, expected: T, extra: extra);

/// May not be on top when go_router loses extra, so don't pop
class MissingExtraPage extends ConsumerStatefulWidget {
  const MissingExtraPage({
    super.key,
    required this.route,
    required this.expected,
    required this.extra,
  });

  final String route;

  final Type expected;

  final Object? extra;

  String get description =>
      'Route "$route" expected $expected as its extra, got '
      '${extra == null ? 'null' : extra.runtimeType}';

  @override
  ConsumerState<MissingExtraPage> createState() => _MissingExtraPageState();
}

class _MissingExtraPageState extends ConsumerState<MissingExtraPage> {
  @override
  void initState() {
    super.initState();
    recordError(
      StateError(widget.description),
      stack: StackTrace.current,
      source: 'router',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: ErrorState(
        detail: ref.watch(developerModeStateProvider)
            ? widget.description
            : null,
        secondaryLabel: context.l10n.go_back,
        secondaryIcon: Symbols.arrow_back_rounded,
        onSecondary: () => context.canPop()
            ? context.pop()
            : context.go(
                homeLocation(
                  ref.read(navigationOrderStateProvider),
                  ref.read(hideItemsStateProvider),
                ),
              ),
      ),
    );
  }
}
