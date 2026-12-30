import 'dart:typed_data';

import 'package:mangayomi/src/rust/api/aidoku_wasm.dart' as rust;

class SettingsStore {
  SettingsStore._();
  static final SettingsStore shared = SettingsStore._();

  final Map<String, Object?> _storage = {};
  final _read = <String, Object? Function(String text)>{};

  Object? object(String key) => _storage[key];

  void readWith(String key, Object? Function(String text) read) {
    _read[key] = read;
    if (_storage[key] case final String text) setValue(key, text);
  }

  void setValue(String key, Object? value) {
    if (value is String) value = _read[key]?.call(value) ?? value;
    if (value == null) {
      _storage.remove(key);
      try {
        rust.setAidokuDefaultSetting(key: key, valueType: 0, value: '');
      } catch (_) {}
    } else {
      _storage[key] = value;
      try {
        if (value is bool) {
          rust.setAidokuDefaultSetting(
            key: key,
            valueType: 1,
            value: value.toString(),
          );
        } else if (value is int) {
          rust.setAidokuDefaultSetting(
            key: key,
            valueType: 2,
            value: value.toString(),
          );
        } else if (value is double) {
          rust.setAidokuDefaultSetting(
            key: key,
            valueType: 3,
            value: value.toString(),
          );
        } else if (value is String) {
          rust.setAidokuDefaultSetting(key: key, valueType: 4, value: value);
        } else if (value is Uint8List) {
          rust.setAidokuDefaultSetting(
            key: key,
            valueType: 6,
            value: [for (final b in value) b.toRadixString(16).padLeft(2, '0')]
                .join(),
          );
        } else if (value is List) {
          rust.setAidokuDefaultSetting(
            key: key,
            valueType: 5,
            value: value.map((e) => '$e').join('\u001f'),
          );
        }
      } catch (_) {}
    }
  }

  void forget(String sourceKey) {
    for (final key in [..._storage.keys]) {
      if (key.startsWith('$sourceKey.')) setValue(key, null);
    }
  }

  void clear() {
    _storage.clear();
  }
}
