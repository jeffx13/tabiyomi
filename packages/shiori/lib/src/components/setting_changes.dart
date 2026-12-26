import 'package:material_ui/material_ui.dart';

class ShioriSettingChanges extends InheritedWidget {
  const ShioriSettingChanges({
    super.key,
    required this.onChanged,
    required super.child,
  });

  final ValueChanged<String> onChanged;

  static ValueChanged<String>? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ShioriSettingChanges>()
      ?.onChanged;

  @override
  bool updateShouldNotify(ShioriSettingChanges oldWidget) =>
      onChanged != oldWidget.onChanged;
}
