import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_lock.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';

class ReaderChrome extends ChangeNotifier {
  ReaderChrome(this.ref);

  final WidgetRef ref;
  bool _disposed = false;

  bool barsShown = false;

  void toggleBars() {
    barsShown = !barsShown;
    notifyListeners();
  }

  bool zonesShown = false;
  Timer? _zonesTimer;

  void showZones() {
    if (readerLock.locked.value) return;
    zonesShown = true;
    notifyListeners();
  }

  void hideZonesSoon() {
    _zonesTimer?.cancel();
    _zonesTimer = Timer(const Duration(seconds: 3), () {
      if (zonesShown) closeZones();
    });
  }

  void closeZones() {
    zonesShown = false;
    notifyListeners();
  }

  void clear() {
    barsShown = false;
    zonesShown = false;
    notifyListeners();
  }

  bool isFlashing = false;
  Color flashColor = Colors.black;
  int _pagesTurned = 0;

  Future<void> flash() async {
    if (_disposed || !ref.read(flashOnPageChangeStateProvider)) return;
    if (++_pagesTurned % ref.read(flashIntervalStateProvider) != 0) return;

    final duration = ref.read(flashDurationStateProvider);
    final option = ref.read(flashColorStateProvider);

    void show(Color color) {
      isFlashing = true;
      flashColor = color;
      notifyListeners();
    }

    show(option == 0 ? Colors.black : Colors.white);
    if (option == 2) {
      await Future.delayed(Duration(milliseconds: duration ~/ 2));
      if (_disposed) return;
      show(Colors.black);
      await Future.delayed(Duration(milliseconds: duration ~/ 2));
    } else {
      await Future.delayed(Duration(milliseconds: duration));
    }
    if (_disposed) return;
    isFlashing = false;
    notifyListeners();
  }

  bool hintShown = true;

  bool namingChapter = false;
  Timer? _hintTimer;

  void hint({required bool chapter}) {
    hintShown = true;
    namingChapter = chapter;
    notifyListeners();
    _hintTimer?.cancel();
    _hintTimer = Timer(Duration(milliseconds: chapter ? 2000 : 1800), () {
      hintShown = false;
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _zonesTimer?.cancel();
    _hintTimer?.cancel();
    super.dispose();
  }
}
