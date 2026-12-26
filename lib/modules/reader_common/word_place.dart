library;

import 'package:mangayomi/models/manga.dart';

const _page = 'page:', _time = 'time:';

String placeOfPage(int index) => '$_page$index';

int? pageOfPlace(String? place) => place != null && place.startsWith(_page)
    ? int.tryParse(place.substring(_page.length))
    : null;

String placeOfTime(Duration at) => '$_time${at.inMilliseconds}';

Duration? timeOfPlace(String? place) =>
    switch (place != null && place.startsWith(_time)
    ? int.tryParse(place.substring(_time.length))
    : null) {
      final ms? => Duration(milliseconds: ms),
      null => null,
    };

ItemType kindOfPlace(String? place) => pageOfPlace(place) != null
    ? ItemType.manga
    : timeOfPlace(place) != null
    ? ItemType.anime
    : ItemType.novel;

({int chapterId, String place})? pendingPlace;

(int, Duration)? tappedPlace;

String? takePendingPlace(int? chapterId) {
  final pending = pendingPlace;
  if (pending == null || pending.chapterId != chapterId) return null;
  pendingPlace = null;
  return pending.place;
}
