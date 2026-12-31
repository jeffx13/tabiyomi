import 'package:go_router/go_router.dart';
import 'package:mangayomi/modules/main_view/widgets/mode_pills.dart';
import 'package:mangayomi/modules/widgets/clear_of_cutout.dart';
import 'package:mangayomi/modules/widgets/still_while_hidden.dart';
import 'package:mangayomi/services/crash_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'router.g.dart';

@riverpod
GoRouter router(Ref ref) => GoRouter(routes: const []);

String homeLocation(List<String> order, List<String> hidden) =>
    order.firstWhere((e) => !hidden.contains(e), orElse: () => '/more');

@riverpod
class RouterCurrentLocationState extends _$RouterCurrentLocationState {
  @override
  String? build() {
    ref.keepAlive();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!ref.mounted) return;
      final router = ref.read(routerProvider);
      void onChange() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (ref.mounted) refresh();
      });
      router.routerDelegate.addListener(onChange);
      ref.onDispose(() => router.routerDelegate.removeListener(onChange));
      refresh();
    });
    return null;
  }

  void refresh() {
    final matches = ref
        .read(routerProvider)
        .routerDelegate
        .currentConfiguration;
    if (matches.isEmpty) return;
    final lastMatch = matches.last;
    final matchList = lastMatch is ImperativeRouteMatch
        ? lastMatch.matches
        : matches;
    state = matchList.uri.toString();
    recordCrashScreen(matchList.uri.path);
  }
}

const massMigrationRoute = 'massMigration';

Page transitionPage({
  required LocalKey key,
  required Widget child,
  String? name,
  bool pills = true,
}) {
  return MaterialPage(
    key: key,
    name: name,
    child: StillWhileHidden(
      child: pills ? UnderModePills(child: child) : child,
    ),
  );
}

Route<T> createRoute<T>({
  required Widget page,
  bool fullWidth = false,
  String? name,
}) {
  return MaterialPageRoute<T>(
    settings: RouteSettings(name: name),
    builder: (context) => StillWhileHidden(
      child: UnderModePills(
        child: fullWidth ? page : ClearOfCutout(child: page),
      ),
    ),
  );
}
