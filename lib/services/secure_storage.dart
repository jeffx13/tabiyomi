import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Unnamed items are shared with other apps: macOS keychain, iOS App ID
const _service = 'app.tabiyomi';

/// Unsigned macOS builds get -34018 from the data protection keychain
const secureStorage = FlutterSecureStorage(
  iOptions: IOSOptions(accountName: _service),
  mOptions: MacOsOptions(
    accountName: _service,
    usesDataProtectionKeychain: false,
  ),
);

/// Existing items only get this after being deleted and written again
const deviceOnlySecureStorage = FlutterSecureStorage(
  iOptions: IOSOptions(
    accountName: _service,
    accessibility: KeychainAccessibility.unlocked_this_device,
  ),
  mOptions: MacOsOptions(
    accountName: _service,
    usesDataProtectionKeychain: false,
    accessibility: KeychainAccessibility.unlocked_this_device,
  ),
);
