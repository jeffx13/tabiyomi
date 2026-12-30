import 'package:mangayomi/eval/aidoku/log.dart';

List<T> readEach<T>(Object? list, T Function(Map<String, dynamic>) read) {
  final entries = <T>[];
  for (final entry in list is List ? list : const <Object?>[]) {
    try {
      entries.add(read(entry as Map<String, dynamic>));
    } catch (e, st) {
      AidokuLog.error('Package', 'cannot read $entry', e, st);
    }
  }
  return entries;
}

List<String>? textsOf(Object? list) =>
    (list as List?)?.map((entry) => '$entry').toList();

class AidokuSetting {
  const AidokuSetting({this.key = '', this.title = '', required this.kind});

  factory AidokuSetting.fromJson(Map<String, dynamic> json) => AidokuSetting(
    key: json['key'] as String? ?? '',
    title: json['title'] as String? ?? '',
    kind: SettingKind.fromJson(json),
  );

  final String key;
  final String title;
  final SettingKind kind;
}

sealed class SettingKind {
  const SettingKind();

  factory SettingKind.fromJson(Map<String, dynamic> json) {
    final fallback = json['default'];
    double? number(Object? value) => (value as num?)?.toDouble();

    return switch (json['type']) {
      null ||
      'group' ||
      'page' => GroupSetting(readEach(json['items'], AidokuSetting.fromJson)),
      'select' || 'picker' => SelectSetting(
        values: textsOf(json['values']) ?? const [],
        titles: textsOf(json['titles']),
        defaultValue: fallback?.toString(),
      ),
      'multi-select' => MultiSelectSetting(
        values: textsOf(json['values']) ?? const [],
        titles: textsOf(json['titles']),
        defaultValue: textsOf(fallback),
      ),
      'switch' || 'toggle' => ToggleSetting(
        subtitle: json['subtitle'] as String?,
        defaultValue: fallback as bool? ?? false,
      ),
      'stepper' => StepperSetting(
        minimumValue: number(json['minimumValue']) ?? 0,
        maximumValue: number(json['maximumValue']) ?? 100,
        stepValue: number(json['stepValue']),
        defaultValue: number(fallback),
      ),
      'segment' => SegmentSetting(
        options: textsOf(json['options']) ?? const [],
        defaultValue: (fallback as num?)?.toInt(),
      ),
      'text' => TextSetting(
        placeholder: json['placeholder'] as String?,
        defaultValue: fallback?.toString(),
      ),
      'editable-list' => EditableListSetting(
        placeholder: json['placeholder'] as String?,
        defaultValue: textsOf(fallback),
      ),
      _ => const UnshownSetting(),
    };
  }
}

class GroupSetting extends SettingKind {
  const GroupSetting(this.items);
  final List<AidokuSetting> items;
}

class SelectSetting extends SettingKind {
  const SelectSetting({required this.values, this.titles, this.defaultValue});
  final List<String> values;
  final List<String>? titles;
  final String? defaultValue;
}

class MultiSelectSetting extends SettingKind {
  const MultiSelectSetting({
    required this.values,
    this.titles,
    this.defaultValue,
  });
  final List<String> values;
  final List<String>? titles;
  final List<String>? defaultValue;
}

class ToggleSetting extends SettingKind {
  const ToggleSetting({this.subtitle, this.defaultValue = false});
  final String? subtitle;
  final bool defaultValue;
}

class StepperSetting extends SettingKind {
  const StepperSetting({
    required this.minimumValue,
    required this.maximumValue,
    this.stepValue,
    this.defaultValue,
  });
  final double minimumValue;
  final double maximumValue;
  final double? stepValue;
  final double? defaultValue;
}

class SegmentSetting extends SettingKind {
  const SegmentSetting({required this.options, this.defaultValue});
  final List<String> options;
  final int? defaultValue;
}

class TextSetting extends SettingKind {
  const TextSetting({this.placeholder, this.defaultValue});
  final String? placeholder;
  final String? defaultValue;
}

class EditableListSetting extends SettingKind {
  const EditableListSetting({this.placeholder, this.defaultValue});
  final String? placeholder;
  final List<String>? defaultValue;
}

class UnshownSetting extends SettingKind {
  const UnshownSetting();
}
