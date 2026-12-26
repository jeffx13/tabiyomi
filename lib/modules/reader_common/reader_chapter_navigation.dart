// The old reader is disposed late and must not exit fullscreen
abstract final class ReaderChapterNavigation {
  static bool _isNavigatingToChapter = false;

  static bool get isNavigatingToChapter => _isNavigatingToChapter;

  static void markNavigatingToChapter() => _isNavigatingToChapter = true;

  static void reset() {
    _isNavigatingToChapter = false;
    _openAt = null;
    _instant = false;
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

  static bool consumeInstant() {
    final value = _instant;
    _instant = false;
    return value;
  }
}
