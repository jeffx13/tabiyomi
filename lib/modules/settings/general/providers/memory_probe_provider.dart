import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/memory_probe.dart';

final memoryProbeProvider = Provider<MemoryProbe>((ref) {
  final probe = MemoryProbe();
  ref.onDispose(probe.dispose);
  return probe;
});

class MemoryOverlayVisible extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) {
    final probe = ref.read(memoryProbeProvider);
    if (value) {
      probe.reset();
      probe.start();
    } else {
      probe.stop();
    }
    state = value;
  }
}

final memoryOverlayVisibleProvider =
    NotifierProvider<MemoryOverlayVisible, bool>(MemoryOverlayVisible.new);
