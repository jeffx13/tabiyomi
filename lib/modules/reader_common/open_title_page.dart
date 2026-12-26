import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void openTitlePage(BuildContext context, int id) {
  const location = '/manga-reader/detail';
  final matches = GoRouter.of(context)
      .routerDelegate
      .currentConfiguration
      .matches
      .whereType<ImperativeRouteMatch>()
      .where((m) => m.matches.uri.path == location && m.matches.extra == id);
  if (matches.isEmpty) return context.pushReplacement(location, extra: id);
  // The router gives the page no name, so match by key
  final under = matches.last.pageKey;
  Navigator.of(context).popUntil(
    (route) => (route.settings as Page?)?.key == under || route.isFirst,
  );
}
