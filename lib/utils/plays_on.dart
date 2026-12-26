import 'package:flutter/foundation.dart';
import 'package:mangayomi/models/chapter.dart';

abstract interface class PlaysOn implements Listenable {
  Chapter get episode;

  String? get part;

  double? get progress;

  bool get playing;

  bool get loading;

  String? get notice;

  void toggle();
  void skipBack();

  void end({bool save = true});
}

final playsOn = ValueNotifier<PlaysOn?>(null);

final playerOpen = ValueNotifier(false);
