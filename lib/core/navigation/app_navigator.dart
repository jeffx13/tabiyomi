import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

final GlobalKey<NavigatorState> onboardingNavigatorKey =
    GlobalKey<NavigatorState>();

BuildContext Function() pageOr(BuildContext context) =>
    () => context.mounted
    ? context
    : navigatorKey.currentContext ??
          onboardingNavigatorKey.currentContext ??
          context;

class AppNavigator {
  const AppNavigator._();

  static bool get ready => navigatorKey.currentContext != null;

  static BuildContext? get context => navigatorKey.currentContext;

  static void push(String location, {Object? extra}) {
    navigatorKey.currentContext?.push(location, extra: extra);
  }
}
