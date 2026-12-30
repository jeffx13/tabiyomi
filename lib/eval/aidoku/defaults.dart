import 'dart:async';

import 'package:mangayomi/eval/aidoku/log.dart';
import 'package:mangayomi/eval/aidoku/setting.dart';
import 'package:mangayomi/eval/aidoku/settings_store.dart';
import 'package:mangayomi/eval/kept_value.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_preference_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';

class AidokuDefaults {
  final Source source;
  const AidokuDefaults(this.source);

  void keep(String settingsKey, String key, Object? value) {
    final id = source.id;
    // Don't save sign-ins for a source uninstalled while the call ran
    if (id == null || sourceRepository.getById(id)?.isAdded != true) return;
    SettingsStore.shared.setValue(key, value);
    if (!key.startsWith('$settingsKey.')) return;
    final name = key.substring(settingsKey.length + 1);
    unawaited(
      value == null
          ? sourcePreferenceRepository.deleteStringValueByKey(id, name)
          : sourcePreferenceRepository.saveStringValue(
              id,
              name,
              encodeKept(value),
            ),
    );
  }

  /// The engine needs all of these before the source starts
  void restore(String settingsKey, List<AidokuSetting> settings) {
    _fill(settingsKey, settings);
    void put(String? key, Object? value) {
      if (key == null || key.isEmpty || value == null) return;
      SettingsStore.shared.setValue('$settingsKey.$key', value);
    }

    try {
      for (final pref in sourcePreferenceRepository.getAllForSource(
        source.id,
      )) {
        final list = pref.listPreference;
        put(
          pref.key,
          list != null
              ? (list.entryValues != null &&
                        list.valueIndex != null &&
                        list.valueIndex! < list.entryValues!.length
                    ? list.entryValues![list.valueIndex!]
                    : list.valueIndex)
              : pref.checkBoxPreference?.value ??
                    pref.switchPreferenceCompat?.value ??
                    pref.multiSelectListPreference?.values ??
                    pref.editTextPreference?.value,
        );
      }
      for (final kept in sourcePreferenceRepository.getAllStringValues()) {
        if (kept.sourceId != source.id || kept.value == null) continue;
        put(kept.key, decodeKept(kept.value!));
      }
    } catch (e, st) {
      AidokuLog.error('AidokuService', 'restoring settings', e, st);
    }
  }

  static void _fill(String settingsKey, List<AidokuSetting> settings) {
    final store = SettingsStore.shared;
    for (final AidokuSetting(:key, :kind) in settings) {
      final name = '$settingsKey.$key';
      final Object? fallback;
      switch (kind) {
        case GroupSetting(:final items):
          _fill(settingsKey, items);
          continue;
        case SelectSetting(:final values, :final defaultValue):
          fallback = defaultValue ?? values.firstOrNull;
        case MultiSelectSetting(:final defaultValue):
          fallback = defaultValue;
        case ToggleSetting(:final defaultValue):
          fallback = defaultValue;
        case StepperSetting(:final defaultValue, :final minimumValue):
          store.readWith(name, double.tryParse);
          fallback = defaultValue ?? minimumValue;
        case SegmentSetting(:final defaultValue):
          store.readWith(name, int.tryParse);
          fallback = defaultValue ?? 0;
        case TextSetting(:final defaultValue):
          fallback = defaultValue;
        case EditableListSetting(:final defaultValue):
          store.readWith(
            name,
            (text) => [
              for (final entry in text.split(','))
                if (entry.trim() case final entry when entry.isNotEmpty) entry,
            ],
          );
          fallback = defaultValue;
        case UnshownSetting():
          continue;
      }
      if (key.isNotEmpty && fallback != null && store.object(name) == null) {
        store.setValue(name, fallback);
      }
    }
  }
}
