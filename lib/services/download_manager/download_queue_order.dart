import 'package:flutter/foundation.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/repositories/settings_repository.dart';

class DownloadQueueOrder {
  static final changes = ValueNotifier<int>(0);

  static List<int> get order =>
      settingsRepository.current.downloadQueueOrder ?? const [];

  static Future<void> setOrder(List<int> ids) async {
    await settingsRepository.update((s) => s.downloadQueueOrder = ids);
    changes.value++;
  }

  static Future<void> forget(Set<int> ids) async {
    if (!order.any(ids.contains)) return;
    await setOrder([...order.where((id) => !ids.contains(id))]);
  }

  static Future<void> putFirst(int id) =>
      setOrder([id, ...order.where((other) => other != id)]);

  static int Function(int id) positions() {
    final ord = order;
    final rank = <int, int>{for (var i = 0; i < ord.length; i++) ord[i]: i};
    return (id) => rank[id] ?? ord.length + id;
  }

  static List<int> move(
    List<int> ids,
    bool Function(int id) moved, {
    required bool toTop,
  }) {
    final group = ids.where(moved).toList();
    final rest = ids.where((id) => !moved(id)).toList();
    return toTop ? [...group, ...rest] : [...rest, ...group];
  }

  static List<Download> sorted(List<Download> items) {
    final position = positions();
    return [...items]
      ..sort((a, b) => position(a.id ?? 0).compareTo(position(b.id ?? 0)));
  }
}
