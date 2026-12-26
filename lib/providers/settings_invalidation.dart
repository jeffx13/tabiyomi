import 'package:flutter_riverpod/flutter_riverpod.dart';

final settingsRowProvider = Provider<Object>((ref) => Object());

void invalidateSettingsDerivedProviders(Ref ref) =>
    ref.invalidate(settingsRowProvider);
