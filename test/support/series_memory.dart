import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/series_memory.dart';

void useSeriesMemory(Map<String, Map<String, dynamic>> memory) {
  final read = SeriesMemory.read, write = SeriesMemory.write;
  addTearDown(() {
    SeriesMemory.read = read;
    SeriesMemory.write = write;
  });
  memory.clear();
  SeriesMemory.read = (series, kind) => memory['$series $kind'];
  SeriesMemory.write = (series, kind, value) =>
      memory['$series $kind'] = value!;
}
