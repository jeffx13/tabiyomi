import 'dart:async';

import 'package:mangayomi/modules/manga_reader/managers/reader_position.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_controller_mixin.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';

class PlaceKeeper {
  PlaceKeeper(this.at);

  final ReaderPosition at;

  final _reading = Stopwatch()..start();
  int _counted = 0;
  Timer? _soon;
  final _left = LeftPlace();

  /// Saved on scroll, the list is gone by the time the reader closes
  double? spot;

  void save() {
    if (_left.overtaken(at.chapter, at.readIndex)) return;
    savePage();
    writeHistory();
  }

  void saveSoon() {
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 4), save);
  }

  void writeHistory({bool leaving = false}) {
    final seconds = _reading.elapsed.inSeconds;
    final glanced = _left.glanced(at.chapter, at.readIndex, seconds - _counted);
    final written = at.controller.setHistoryUpdate(
      elapsedSeconds: seconds - _counted,
      glance: leaving || glanced || at.controller.visiting,
    );
    _counted = seconds;
    unawaited(_left.saved(at.chapter, at.readIndex, written: written));
  }

  // Called from dispose, so no provider reads and no throws
  void savePage() {
    final index = at.page?.index;
    if (index == null) return;
    at.controller.setPageIndex(
      index,
      true,
      at.urlModel.pageUrls,
      whole: at.showsWholePages,
    );
    if (spot case final spot?) at.controller.saveSpot(index, spot);
  }

  void pause() => _reading.stop();

  void resume() => _reading.start();

  void close({required bool switching}) {
    _reading.stop();
    _soon?.cancel();
    if (_left.overtaken(at.chapter, at.readIndex)) return;
    writeHistory(leaving: switching);
    at.controller.endPeek(at.urlModel.pageUrls);
    savePage();
  }

  PlaceInChapter? get here => switch (at.page?.index) {
    final page? => (page: page, spot: spot),
    null => null,
  };
}
