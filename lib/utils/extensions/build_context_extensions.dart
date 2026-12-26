import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

bool sizeWantsNavRail(Size size) => size.shortestSide >= 600;

bool isSideways(Size size) =>
    !isTv && size.width > size.height && size.height < 500;

bool wantsNavRail(Size size, {bool glassPicked = false}) =>
    isSideways(size) || sizeWantsNavRail(size) && !glassPicked;

extension BuildContextExtensions on BuildContext {
  Color get primaryColor {
    return Theme.of(this).primaryColor;
  }

  Color get textColor {
    return themeData.textTheme.bodyLarge!.color!;
  }

  ThemeData get themeData {
    return Theme.of(this);
  }

  double height(double data) {
    return MediaQuery.of(this).size.height * data;
  }

  double width(double data) {
    return MediaQuery.of(this).size.width * data;
  }

  bool get isTablet {
    return MediaQuery.of(this).size.width >= 600;
  }
}
