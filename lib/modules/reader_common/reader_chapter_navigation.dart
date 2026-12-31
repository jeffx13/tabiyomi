typedef PlaceInChapter = ({int page, double? spot});

// The old reader is disposed late and must not exit fullscreen
abstract final class ReaderChapterNavigation {
  static bool _isNavigatingToChapter = false;

  static bool get isNavigatingToChapter => _isNavigatingToChapter;

  static void markNavigatingToChapter() => _isNavigatingToChapter = true;

  static void reset() {
    _isNavigatingToChapter = false;
    _openAt = null;
    _place = null;
    _instant = false;
  }

  static void Function() takeBack() {
    final (navigates, at, place, instant) = (
      _isNavigatingToChapter,
      _openAt,
      _place,
      _instant,
    );
    reset();
    return () {
      _isNavigatingToChapter = navigates;
      _openAt = at;
      _place = place;
      _instant = instant;
    };
  }

  static bool consume() {
    final value = _isNavigatingToChapter;
    _isNavigatingToChapter = false;
    return value;
  }

  static double? _openAt;
  static bool _instant = false;

  static void openInstantly({required double at}) {
    _openAt = at;
    _instant = true;
  }

  static double? consumeOpenAt() {
    final value = _openAt;
    _openAt = null;
    return value;
  }

  static PlaceInChapter? _place;

  static void openAgainAt(PlaceInChapter? place) => _place = place;

  static PlaceInChapter? consumePlace() {
    final value = _place;
    _place = null;
    return value;
  }

  static bool consumeInstant() {
    final value = _instant;
    _instant = false;
    return value;
  }
}
