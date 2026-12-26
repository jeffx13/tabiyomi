import 'dart:async';

import 'package:flutter/widgets.dart';

final keptMessages = ValueNotifier<int>(0);

void onceMessagesAreGone(VoidCallback act) {
  if (keptMessages.value == 0) return act();
  void gone() {
    if (keptMessages.value > 0) return;
    keptMessages.removeListener(gone);
    act();
  }

  keptMessages.addListener(gone);
}

void Function() afterUndo(void Function() act) {
  Timer? timer;
  AppLifecycleListener? leaving;
  var done = false;
  void stop() {
    done = true;
    timer?.cancel();
    leaving?.dispose();
    leaving = null;
  }

  void go() {
    if (done) return;
    stop();
    act();
  }

  // The message stays for 10 s
  timer = Timer(const Duration(seconds: 11), () => onceMessagesAreGone(go));
  leaving = AppLifecycleListener(onHide: go);
  return stop;
}
