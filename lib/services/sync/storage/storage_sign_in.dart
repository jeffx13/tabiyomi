import 'dart:convert';
import 'dart:math';

import 'package:mangayomi/services/secure_storage.dart';

class WebDavSignIn {
  const WebDavSignIn({
    required this.address,
    required this.user,
    required this.password,
    this.basic = false,
  });

  static const key = 'sync_webdav';

  final String address;
  final String user;
  final String password;

  final bool basic;

  static Future<WebDavSignIn?> load() async {
    final stored = await deviceOnlySecureStorage.read(key: key);
    if (stored == null) return null;
    final json = jsonDecode(stored) as Map<String, dynamic>;
    return WebDavSignIn(
      address: json['address'] as String,
      user: json['user'] as String,
      password: json['password'] as String,
      basic: json['basic'] == true,
    );
  }

  Future<void> save() => deviceOnlySecureStorage.write(
    key: key,
    value: jsonEncode({
      'address': address,
      'user': user,
      'password': password,
      'basic': basic,
    }),
  );
}

const _deviceKey = 'sync_storage_device';

/// Not backed up, devices sharing an id overwrite each other's files
Future<String> storageDeviceId([Random? random]) async {
  final stored = await deviceOnlySecureStorage.read(key: _deviceKey);
  if (stored != null) return stored;
  random ??= Random.secure();
  final id = [
    for (var i = 0; i < 8; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
  await deviceOnlySecureStorage.write(key: _deviceKey, value: id);
  return id;
}
