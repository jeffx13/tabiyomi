import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/modules/main_view/app_scroll_behavior.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

ThemeData testTheme({
  Brightness brightness = Brightness.light,
  ShioriDensity density = ShioriDensity.phone,
}) => buildShioriTheme(
  brightness: brightness,
  colors: brightness == Brightness.light
      ? FlexColor.schemesList[2].light
      : FlexColor.schemesList[2].dark,
  tintSurfaces: false,
  blendLevel: 10,
  density: density,
);

Widget testApp(
  Widget home, {
  ThemeData? theme,
  Locale locale = const Locale('en'),
  GlobalKey<NavigatorState>? navigatorKey,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  navigatorKey: navigatorKey,
  theme: theme ?? testTheme(),
  locale: locale,
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  scrollBehavior: const AppScrollBehavior(),
  builder: MessageHost.over,
  home: home,
);

Widget testRouterApp(
  GoRouter router, {
  ThemeData? theme,
  Locale locale = const Locale('en'),
}) => MaterialApp.router(
  debugShowCheckedModeBanner: false,
  theme: theme ?? testTheme(),
  locale: locale,
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  scrollBehavior: const AppScrollBehavior(),
  builder: MessageHost.over,
  routerConfig: router,
);

void useScreen(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}
