import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/book_reader/book_keeper.dart';
import 'package:mangayomi/modules/book_reader/book_notes.dart';
import 'package:mangayomi/modules/book_reader/book_page.dart';
import 'package:mangayomi/modules/book_reader/book_place.dart';
import 'package:mangayomi/modules/book_reader/open_book.dart';
import 'package:mangayomi/providers/listening_memory.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/modules/reader_common/word_place.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/providers/l10n_providers.dart';

typedef BookBack = ({String label, VoidCallback go, VoidCallback? gone});

class BookWayBack {
  BookWayBack(
    this.book,
    this.keeper,
    this.page,
    this.context,
    this.ref, {
    required this.changed,
  });

  final OpenBook book;
  final BookKeeper keeper;
  final BookPage page;
  final BuildContext context;
  final WidgetRef ref;
  final VoidCallback changed;

  BookBack? back;

  int _moves = 0;

  ({
    BookBack? back,
    int moves,
    LookedPlace? visit,
    bool? over,
    HeardPlace? stoppedAt,
    VoidCallback again,
  })?
  _before;

  void _leave(VoidCallback again) => _before = (
    back: back,
    moves: _moves,
    visit: keeper.visit,
    over: keeper.visit?.over,
    stoppedAt: keeper.stoppedAt,
    again: again,
  );

  VoidCallback? stay() {
    final before = _before;
    if (before == null) return null;
    _before = null;
    back = before.back;
    _moves = before.moves;
    keeper
      ..visit = (before.visit?..over = before.over!)
      ..stoppedAt = before.stoppedAt;
    changed();
    return before.again;
  }

  void _offer(BookBack offered) {
    back = offered;
    _moves = 0;
  }

  String _hereLabel(Map<String, dynamic> at) {
    final current = ((at['location'] as Map?)?['current'] as num?)?.toInt();
    final number = at['printPage'] ?? (current == null ? null : current + 1);
    return number == null
        ? context.l10n.book_back
        : context.l10n.book_back_to_page('$number');
  }

  void offer(Map<String, dynamic> from) {
    final cfi = from['cfi'];
    if (cfi is! String) return;
    _offer((
      label: _hereLabel(from),
      go: () {
        keeper.visit?.over = true;
        unawaited(page.call('goTo', [cfi]));
      },
      gone: null,
    ));
    changed();
  }

  Future<void> jump(String name, List<Object?> args) async {
    final at = keeper.at;
    _leave(() => jump(name, args));
    keeper.visit?.over = true;
    keeper.stoppedAt = null;
    if (at != null) offer(at);
    await page.call(name, args);
  }

  Future<void> look(String name, List<Object?> args) async {
    _leave(() => look(name, args));
    keeper.stoppedAt = null;
    if (keeper.visit case final visit?) {
      visit
        ..read = 0
        ..over = false;
    } else if (keeper.at case final at?) {
      keeper.save();
      keeper.visit = LookedPlace(keeper.row);
      offer(at);
    }
    await page.call(name, args);
  }

  Future<void> lookAt(BookMark mark) async {
    if (mark.index case final index?) {
      return look('goToStored', [mark.note.cfi, index, mark.note.id]);
    }
    pendingPlace = (chapterId: mark.row.id!, place: mark.note.cfi);
    ReaderChapterNavigation.markNavigatingToChapter();
    unawaited(
      pushReplacementMangaReaderView(context: context, chapter: mark.row),
    );
  }

  String? get pageCfi => keeper.at?['cfi'] as String?;

  static double _screens(Map<String, dynamic>? from, Map<String, dynamic> to) {
    if (from == null) return 0;
    final a = (from['index'] as num?)?.toInt() ?? 0;
    final b = (to['index'] as num?)?.toInt() ?? 0;
    if (a != b) return (b - a).sign.toDouble();
    final moved =
        ((to['sectionFraction'] as num?)?.toDouble() ?? 0) -
        ((from['sectionFraction'] as num?)?.toDouble() ?? 0);
    final screen = (to['share'] as num?)?.toDouble() ?? 0;
    return screen > 0 ? moved / screen : moved.sign;
  }

  void follow(Map<String, dynamic> m) {
    if (!BookKeeper.reading.contains(m['reason'])) _before = null;
    final visit = keeper.visit;
    if (visit == null) return;
    if (BookKeeper.reading.contains(m['reason'])) {
      visit.read += _screens(keeper.at, m);
    }
    if (visit.over) {
      keeper.visit = null;
    } else if (visit.read >= 2.9) {
      keeper.visit = null;
      back = null;
    } else if ((visit.needsChip, visit.from) case (true, final from?)) {
      visit.needsChip = false;
      _offer((
        label: _readingLabel(from, m),
        go: () => _goToReading(from),
        gone: null,
      ));
    }
  }

  void turned() {
    if (keeper.visit == null && back != null && ++_moves > 3) drop();
  }

  String _readingLabel(Chapter from, Map<String, dynamic> at) {
    final saved = keeper.positionOf(from);
    final total = ((at['location'] as Map?)?['total'] as num?)?.toInt();
    final f = (saved?['f'] as num?)?.toDouble();
    final number =
        saved?['page'] ??
        (total == null || f == null ? null : (f * total).floor() + 1);
    return number == null
        ? context.l10n.book_back
        : context.l10n.book_back_to_page('$number');
  }

  void _goToReading(Chapter from) {
    final index = book.rows.indexWhere((r) => r.id == from.id);
    if (index < 0) {
      ReaderChapterNavigation.markNavigatingToChapter();
      context.pushReplacement('/novelReaderView', extra: from.id);
      return;
    }
    keeper.visit?.over = true;
    var place = openingPlace(
      at: null,
      pendingCfi: null,
      index: index,
      section: from.url ?? '',
      web: book.web,
      saved: keeper.positionOf(from),
      lastPageRead: from.lastPageRead,
      fresh: false,
    );
    if (place.isEmpty) place = {'section': book.web ? '$index' : from.url};
    unawaited(page.call('showPlace', [place]));
  }

  void offerTimerStart() {
    if (!context.mounted ||
        book.info == null ||
        back != null ||
        keeper.visit != null) {
      return;
    }
    final slept = ref.read(listeningMemoryProvider).slept;
    final index = book.rows.indexWhere((r) => r.id == slept?.chapterId);
    if (slept == null || index < 0) return;
    final memory = ref.read(listeningMemoryProvider.notifier);
    void forget() => memory.keepSlept(null);
    _offer((
      label: context.l10n.book_back_to_timer,
      go: () {
        forget();
        keeper.stoppedAt = slept;
        final place = openingPlace(
          at: null,
          pendingCfi: null,
          index: index,
          section: book.rows[index].url ?? '',
          web: book.web,
          saved: slept.place,
          lastPageRead: null,
          fresh: false,
        );
        unawaited(page.call('showPlace', [place]));
      },
      gone: forget,
    ));
    changed();
  }

  void forgetTimerStart() {
    if (back?.gone == null) return;
    back = null;
    changed();
  }

  void drop() {
    back?.gone?.call();
    back = null;
    changed();
  }

  void take() {
    final go = back?.go;
    back = null;
    changed();
    go?.call();
  }

  void reset() {
    back = null;
    final visit = keeper.visit;
    visit?.needsChip = visit.from != null;
  }
}
