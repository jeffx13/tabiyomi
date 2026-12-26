// AES zip's PBKDF2 is weak (1,000 SHA-1 rounds), so stretch the password
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

const _rounds = 600000;

/// Stops a crafted file name from hanging the device for hours
const _mostRounds = 10000000;

typedef BackupLock = ({Uint8List salt, int rounds});

final _locked = RegExp(
  r'\.locked-(\d{1,8})-((?:[0-9a-f]{2}){16})\.backup\.db$',
);

BackupLock newBackupLock() {
  final random = Random.secure();
  return (
    salt: Uint8List.fromList(List.generate(16, (_) => random.nextInt(256))),
    rounds: _rounds,
  );
}

String backupEntryName(String name, BackupLock? lock) {
  if (lock == null) return '$name.backup.db';
  final salt = [
    for (final byte in lock.salt) byte.toRadixString(16).padLeft(2, '0'),
  ].join();
  return '$name.locked-${lock.rounds}-$salt.backup.db';
}

BackupLock? backupLockOf(String entryName) {
  final match = _locked.firstMatch(entryName);
  if (match == null) return null;
  final rounds = int.parse(match[1]!);
  if (rounds < 1 || rounds > _mostRounds) return null;
  final hex = match[2]!;
  return (
    salt: Uint8List.fromList([
      for (var i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ]),
    rounds: rounds,
  );
}

Uint8List pbkdf2(String password, List<int> salt, int rounds) {
  final hmac = Hmac(sha256, utf8.encode(password));
  var block = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
  final key = Uint8List.fromList(block);
  for (var round = 1; round < rounds; round++) {
    block = hmac.convert(block).bytes;
    for (var i = 0; i < key.length; i++) {
      key[i] ^= block[i];
    }
  }
  return key;
}

String zipPasswordFor(String password, BackupLock? lock) => lock == null
    ? password
    : base64Url.encode(pbkdf2(password, lock.salt, lock.rounds));

bool backupEntryIsWhole(
  ZipFileHeader header,
  ArchiveFile entry,
  List<int> content, {
  required String? zipPassword,
  required bool authenticate,
}) {
  if (header.crc32 != 0 && getCrc32(content) != header.crc32) return false;
  if (!authenticate || zipPassword == null) return true;
  final stored = (entry.rawContent! as ZipFile).getRawContent();
  const salt = 16, check = 2, code = 10, keySize = 32;
  if (stored.length < salt + check + code) return false;
  final keys = ZipFile.deriveKey(
    zipPassword,
    Uint8List.sublistView(stored, 0, salt),
    derivedKeyLength: keySize,
  );
  final mac = Hmac(sha1, keys.sublist(keySize, keySize * 2))
      .convert(
        Uint8List.sublistView(stored, salt + check, stored.length - code),
      )
      .bytes;
  var difference = 0;
  for (var i = 0; i < code; i++) {
    difference |= mac[i] ^ stored[stored.length - code + i];
  }
  return difference == 0;
}
