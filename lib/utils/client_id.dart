import 'dart:math';

import 'package:mangayomi/repositories/changed_part_repository.dart';

/// Stay within 2^52 so ids survive JSON
final _random = Random.secure();

const _maxClientId = 0xFFFFFFFFFFFFF;

int generateClientId() {
  final high = _random.nextInt(1 << 32);
  final low = _random.nextInt(1 << 32);
  final combined = (high << 32) | low;
  final value = combined & _maxClientId;
  // 0 means "not yet assigned" in sync
  return value == 0 ? 1 : value;
}

Future<void> backfillMissingClientIds() =>
    changedPartRepository.backfillMissingClientIds(generateClientId);
