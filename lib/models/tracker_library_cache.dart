import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/track_search.dart';
part 'tracker_library_cache.g.dart';

@collection
@Name("Tracker Library Cache")
class TrackerLibraryCache {
  Id get id => fastHash(key);

  late String key;

  List<TrackSearch> tracks = [];

  late DateTime savedAt;

  bool due = false;
}

/// FNV-1a 64-bit, Isar's recommended string to Id hash
int fastHash(String string) {
  var hash = 0xcbf29ce484222325;
  var i = 0;
  while (i < string.length) {
    final codeUnit = string.codeUnitAt(i++);
    hash ^= codeUnit >> 8;
    hash *= 0x100000001b3;
    hash ^= codeUnit & 0xFF;
    hash *= 0x100000001b3;
  }
  return hash;
}
