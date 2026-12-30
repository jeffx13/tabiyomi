import 'package:mangayomi/eval/aidoku/setting.dart';
import 'package:mangayomi/eval/aidoku/settings_store.dart';
import 'package:mangayomi/eval/model/source_preference.dart';

List<SourcePreference> aidokuPreferences(
  List<AidokuSetting> settings,
  String settingsKey,
  int? sourceId,
) {
  final preferences = <SourcePreference>[];

  void processSetting(AidokuSetting setting, {String? groupTitle}) {
    final key = setting.key;
    final title = setting.title.isNotEmpty ? setting.title : key;
    final val = setting.kind;

    if (val is GroupSetting) {
      for (final item in val.items) {
        processSetting(
          item,
          groupTitle: setting.title.isNotEmpty ? setting.title : groupTitle,
        );
      }
      return;
    }

    if (key.isEmpty) return;

    final currentVal = SettingsStore.shared.object('$settingsKey.$key');

    void addList(List<String> entries, List<String> values, int at) =>
        preferences.add(
          SourcePreference(
            key: key,
            sourceId: sourceId,
            listPreference: ListPreference(
              title: title,
              summary: groupTitle,
              entries: entries,
              entryValues: values,
              valueIndex: at < 0 ? 0 : at,
            ),
          ),
        );

    if (val is ToggleSetting) {
      final bool isChecked = currentVal is bool
          ? currentVal
          : (currentVal?.toString().toLowerCase() == 'true' ||
                val.defaultValue);
      preferences.add(
        SourcePreference(
          key: key,
          sourceId: sourceId,
          switchPreferenceCompat: SwitchPreferenceCompat(
            title: title,
            summary: val.subtitle ?? groupTitle,
            value: isChecked,
          ),
        ),
      );
    } else if (val is SelectSetting) {
      final entries = val.titles ?? val.values;
      final entryValues = val.values;
      final selectedVal =
          currentVal?.toString() ??
          val.defaultValue ??
          (entryValues.isNotEmpty ? entryValues.first : '');
      addList(entries, entryValues, entryValues.indexOf(selectedVal));
    } else if (val is MultiSelectSetting) {
      final entries = val.titles ?? val.values;
      final entryValues = val.values;
      List<String> selectedValues;
      if (currentVal is List) {
        selectedValues = currentVal.map((e) => e.toString()).toList();
      } else if (currentVal is String && currentVal.isNotEmpty) {
        selectedValues = currentVal
            .replaceAll('[', '')
            .replaceAll(']', '')
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      } else {
        selectedValues = val.defaultValue ?? entryValues;
      }
      preferences.add(
        SourcePreference(
          key: key,
          sourceId: sourceId,
          multiSelectListPreference: MultiSelectListPreference(
            title: title,
            summary: groupTitle,
            entries: entries,
            entryValues: entryValues,
            values: selectedValues,
          ),
        ),
      );
    } else if (val is SegmentSetting) {
      final entries = val.options;
      final entryValues = List.generate(entries.length, (i) => i.toString());
      final selectedIdx = currentVal is int
          ? currentVal
          : (int.tryParse(currentVal?.toString() ?? '') ??
                val.defaultValue ??
                0);
      addList(
        entries,
        entryValues,
        selectedIdx.clamp(0, entries.isNotEmpty ? entries.length - 1 : 0),
      );
    } else if (val is TextSetting) {
      final textVal = currentVal?.toString() ?? val.defaultValue ?? '';
      preferences.add(
        SourcePreference(
          key: key,
          sourceId: sourceId,
          editTextPreference: EditTextPreference(
            title: title,
            summary: val.placeholder ?? groupTitle,
            value: textVal,
            dialogTitle: title,
          ),
        ),
      );
    } else if (val is EditableListSetting) {
      final entries = switch (currentVal) {
        final List list => list.join(', '),
        null => val.defaultValue?.join(', '),
        _ => '$currentVal',
      };
      preferences.add(
        SourcePreference(
          key: key,
          sourceId: sourceId,
          editTextPreference: EditTextPreference(
            title: title,
            summary: (entries ?? '').isEmpty
                ? val.placeholder ?? groupTitle
                : entries,
            value: entries ?? '',
            dialogTitle: title,
          ),
        ),
      );
    } else if (val is StepperSetting) {
      final step = (val.stepValue ?? 0) > 0 ? val.stepValue! : 1.0;
      double at(int i) =>
          double.parse((val.minimumValue + i * step).toStringAsFixed(6));
      final values = [for (var i = 0; at(i) <= val.maximumValue; i++) at(i)];
      final chosen =
          double.tryParse('$currentVal') ??
          val.defaultValue ??
          val.minimumValue;
      final texts = [
        for (final value in values)
          value == value.roundToDouble() ? '${value.toInt()}' : '$value',
      ];
      addList(
        texts,
        texts,
        values.indexWhere((value) => (value - chosen).abs() < step / 2),
      );
    }
  }

  for (final setting in settings) {
    processSetting(setting);
  }

  return preferences;
}
