import 'package:flutter/foundation.dart';

class PulledPlace {
  const PulledPlace({
    required this.mangaId,
    required this.chapterId,
    required this.current,
    this.device,
    this.lastPageRead,
    this.position,
    this.isRead = false,
  });

  final int mangaId;
  final int chapterId;

  final bool current;

  final String? device;
  final String? lastPageRead;
  final String? position;
  final bool isRead;
}

final pulledPlaces = ValueNotifier<List<PulledPlace>>(const []);

PulledPlace? placeFor(
  List<PulledPlace> places, {
  required int? mangaId,
  required int? chapterId,
}) {
  PulledPlace? own;
  for (final place in places) {
    if (place.mangaId != mangaId) continue;
    if (place.current && place.chapterId != chapterId) return place;
    if (place.chapterId == chapterId) own = place;
  }
  return own;
}

class PulledPlaces {
  final _found = <int, PulledPlace>{};

  void moved(PulledPlace place) {
    final before = _found[place.chapterId];
    _found[place.chapterId] = before == null || place.current ? place : before;
  }

  void publish() {
    if (_found.isNotEmpty) pulledPlaces.value = [..._found.values];
  }
}
