import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/reader_common/novel_reader_controller_provider.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:material_ui/material_ui.dart';

class NovelStraightOn {
  NovelStraightOn(this._context, this._readerController, this._chapter);

  final BuildContext _context;
  final NovelReaderController _readerController;
  final Chapter _chapter;

  final double? openAt = ReaderChapterNavigation.consumeOpenAt();

  bool get _reads => (_chapter.archivePath ?? '').isNotEmpty;

  late final _around = _readerController.readNeighbours();

  bool get atEnd => _reads && _around.next != null;

  bool _turning = false;
  double _pulled = 0;

  static const _pull = 72.0;

  void pull(ScrollNotification notification) {
    if (_turning || notification.depth != 0) return;
    if (notification is ScrollStartNotification) _pulled = 0;
    final m = notification.metrics;
    final double past;
    if (notification is OverscrollNotification &&
        notification.dragDetails != null) {
      past = _pulled += notification.overscroll;
    } else if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null) {
      past = m.pixels > m.maxScrollExtent
          ? m.pixels - m.maxScrollExtent
          : m.pixels < m.minScrollExtent
          ? m.pixels - m.minScrollExtent
          : 0;
    } else {
      return;
    }
    if (past.abs() < _pull) return;
    open(past > 0);
  }

  bool open(bool next) {
    if (_turning || !next && !_reads) return false;
    final target = next ? _around.next : _around.previous;
    if (target == null) return false;
    _turning = true;
    ReaderChapterNavigation.markNavigatingToChapter();
    if (_reads) ReaderChapterNavigation.openInstantly(at: next ? 0 : 1);
    pushReplacementMangaReaderView(context: _context, chapter: target);
    return true;
  }
}
