import 'package:flutter/widgets.dart';

void restorePlayerFocusBeforeUnmount(FocusNode playerFocusNode) {
  if (playerFocusNode.hasFocus) {
    playerFocusNode.requestFocus();
  }
}
