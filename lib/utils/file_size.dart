import 'dart:math';

import 'package:intl/intl.dart';

extension FileFormatter on num {
  String formattedFileSize() {
    const units = ['B', 'kB', 'MB', 'GB', 'TB'];
    if (this <= 0) return '0\u00A0B';
    final group = (log(this) / log(1000)).floor().clamp(0, units.length - 1);
    return '${NumberFormat('#,##0.#').format(this / pow(1000, group))}\u00A0${units[group]}';
  }
}
