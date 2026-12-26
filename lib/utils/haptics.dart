import 'package:flutter/services.dart';
import 'package:mangayomi/utils/platform_utils.dart';

void selectionHaptic() {
  if (isMobile && !isTv) HapticFeedback.selectionClick();
}
