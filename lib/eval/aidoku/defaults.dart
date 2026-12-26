import 'dart:async';

import 'package:mangayomi/eval/aidoku/aidoku_ext_dart.dart' as aidoku;
import 'package:mangayomi/eval/kept_value.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_preference_repository.dart';

class AidokuDefaults {
  final Source source;
  const AidokuDefaults(this.source);

  void keep(String sourceKey, String key, Object? value) {
    aidoku.SettingsStore.shared.setValue(key, value);
    final id = source.id;
    if (id == null || !key.startsWith('$sourceKey.')) return;
    final name = key.substring(sourceKey.length + 1);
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

  void restore(String sourceKey) {
    void put(String? key, Object? value) {
      if (key == null || key.isEmpty || value == null) return;
      aidoku.SettingsStore.shared.setValue('$sourceKey.$key', value);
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
      aidoku.AidokuLogger.error('AidokuService', 'restoring settings', e, st);
    }
  }
}
