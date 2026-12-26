import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/modules/lookup/ask_services.dart';
import 'package:mangayomi/services/secure_storage.dart';

/// Keys go in secure storage, options end up in backups
abstract final class LookupKeys {
  static const prefix = 'book_lookup_';

  static const deepl = 'book_lookup_deepl_key';
  static const azure = 'book_lookup_azure_key';
  static const ai = 'book_lookup_ai_key';

  static String ask(String id) => id == 'custom' ? ai : '${prefix}ai_${id}_key';

  static final all = [
    deepl,
    azure,
    for (final s in aiServices)
      if (s.takesKey) ask(s.id),
  ];

  static final _values = <String, String>{};
  static var _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    var ok = true;
    await Future.wait([
      for (final k in all)
        deviceOnlySecureStorage
            .read(key: k)
            .then(
              (v) => _values[k] ??= v ?? '',
              onError: (Object _) {
                ok = false;
                return '';
              },
            ),
    ]);
    _loaded = ok;
  }

  static Future<bool> _store(String key) async {
    try {
      for (String? stored; stored != get(key);) {
        final value = stored = get(key);
        await deviceOnlySecureStorage.delete(key: key);
        if (value.isNotEmpty) {
          await deviceOnlySecureStorage.write(key: key, value: value);
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static String get(String key) => _values[key] ?? '';

  static final changed = ValueNotifier(0);

  static Future<bool> set(String key, String value) async {
    final v = value.trim();
    final same = get(key) == v;
    _values[key] = v;
    final stored = await _store(key);
    if (!same) changed.value++;
    return stored;
  }
}
