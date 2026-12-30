import 'package:flutter/widgets.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_lock.dart';

class BookChrome {
  BookChrome({required this.failed, required this.changed});

  final bool Function() failed;
  final VoidCallback changed;

  bool bars = false;

  bool others = false;

  bool pinching = false;

  bool footnote = false;

  bool get locked => readerLock.locked.value && !failed();

  void show({required bool bars}) {
    this.bars = bars;
    changed();
  }

  void hide() {
    if (bars) show(bars: false);
  }

  void toggle() => show(bars: !bars);

  void toggleOthers() {
    others = !(others && bars);
    show(bars: true);
  }

  void pinch({required bool on}) {
    pinching = on;
    if (on) bars = false;
    changed();
  }

  void footnoteOpen({required bool open}) {
    footnote = open;
    if (open) bars = false;
    changed();
  }
}
