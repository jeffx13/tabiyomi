import 'package:flutter/scheduler.dart';

void onceBuilt(VoidCallback tell) {
  final scheduler = SchedulerBinding.instance;
  scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks
      ? scheduler.addPostFrameCallback((_) => tell())
      : tell();
}
