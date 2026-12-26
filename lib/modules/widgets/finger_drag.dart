import 'package:flutter/gestures.dart';
import 'package:shiori/shiori.dart';

const pageEdge = ShioriSpace.s32;

abstract class FingerDrag extends HorizontalDragGestureRecognizer {
  FingerDrag({super.debugOwner, super.supportedDevices});

  final _down = <int>{};
  int get fingers => _down.length;
  bool tracks(int pointer) => _down.contains(pointer);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _down.add(event.pointer);
    super.addAllowedPointer(event);
  }

  @override
  void stopTrackingPointer(int pointer) {
    _down.remove(pointer);
    super.stopTrackingPointer(pointer);
  }
}
