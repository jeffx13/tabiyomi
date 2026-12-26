import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/book_reader/book_place.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/book_reader/open_book.dart';
import 'package:mangayomi/modules/downloads/download_ahead.dart';
import 'package:mangayomi/modules/novel_reader/utils/chapter_finished.dart';
import 'package:mangayomi/modules/novel_reader/utils/reading_time.dart';
import 'package:mangayomi/providers/listening_memory.dart';
import 'package:mangayomi/modules/read_aloud/read_aloud.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_controller_mixin.dart';
import 'package:mangayomi/modules/reader_common/word_place.dart';
import 'package:mangayomi/services/reader/next_chapter.dart';

class LookedPlace {
  LookedPlace(this.from, {this.needsChip = false});

  final Chapter? from;

  bool needsChip;

  double read = 0;

  bool over = false;
}

class BookKeeper {
  BookKeeper(this.book, this.ref)
    : _voice = ref.read(readAloudProvider.notifier);

  final OpenBook book;
  final WidgetRef ref;

  final ReadAloud _voice;

  Map<String, dynamic>? at;

  Chapter? row;
  Chapter? _historyRow;

  LookedPlace? visit;

  HeardPlace? stoppedAt;

  ({HeardPlace heard, bool play})? arrival;

  bool voiceAway = false;

  Map<String, dynamic>? voiceStopped;

  final _stopwatch = Stopwatch();
  int _characters = 0, _words = 0;
  DateTime? _shownAt;
  Timer? _saveTimer;
  final _left = LeftPlace();

  final _finished = <int>{};
  ({DateTime at, double f})? _paceFrom;

  static const reading = {'page', 'scroll', 'snap'};

  Object get _here => '${at?['stored'] ?? at?['cfi']}';

  Chapter rowAt(int? index) =>
      index != null && index >= 0 && index < book.rowOfSection.length
      ? book.rowOfSection[index]
      : row ?? book.opened;

  Chapter? get historyRow => _historyRow;

  Map<String, dynamic>? positionOf(Chapter row) {
    try {
      return jsonDecode(row.position ?? '') as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> opening() {
    final row = this.row ?? book.opened;
    final pending = takePendingPlace(row.id);
    if (pending != null) {
      final from = resumeTargetFor(book.manga, incognito: false);
      _historyRow = resumeChapterFor(book.manga, incognito: false);
      visit = LookedPlace(from, needsChip: from != null);
    }
    final voice = ref.read(readAloudProvider)?.row.id == row.id
        ? ref.read(readAloudProvider.notifier).place
        : null;
    if (at == null) {
      voiceAway = pending != null || voice == null && voiceStopped == null;
    }
    if (pendingReadAloud case final coming?
        when coming.heard.chapterId == row.id) {
      pendingReadAloud = null;
      arrival = coming;
    }
    final saved =
        voiceStopped ?? voice ?? arrival?.heard.place ?? positionOf(row);
    if (at == null && pending == null && voice == null) {
      final spoken = saved?['after'] is String ? saved : saved?['spoken'];
      stoppedAt = spoken is Map
          ? (chapterId: row.id!, place: spoken.cast<String, dynamic>())
          : null;
    }
    final place = openingPlace(
      at: at,
      pendingCfi: pending,
      index: book.rows.indexWhere((r) => r.id == row.id),
      section: row.url ?? '',
      web: book.web,
      saved: saved,
      lastPageRead: row.lastPageRead,
      fresh: !book.rows.any(
        (r) =>
            r.isRead == true ||
            r.position != null ||
            (double.tryParse(r.lastPageRead ?? '') ?? 0) > 0,
      ),
    );
    return pending == null ? place : {...place, 'mark': true};
  }

  void moved(Map<String, dynamic> m, Chapter next) {
    final from = row;
    final read = reading.contains(m['reason']);
    // Auto scroll may never pause long enough to save
    final auto = m['auto'] == true;
    final looking = visit != null;
    if (read) stoppedAt = null;
    if (!looking &&
        from != null &&
        read &&
        next.id != from.id &&
        at?['failed'] != true) {
      final i = book.rows.indexWhere((r) => r.id == from.id);
      if (i >= 0 &&
          i + 1 < book.rows.length &&
          book.rows[i + 1].id == next.id) {
        markRead(from);
      }
    }
    final ahead = fractionOf(m) > fractionOf(at);
    if (!looking &&
        read &&
        (m['atEnd'] == true || m['sectionEnd'] == true && ahead) &&
        m['failed'] != true) {
      markRead(next);
      if (m['atEnd'] == true && next.id == book.rows.last.id) finishBook();
    }
    if (!looking && read && next.id != from?.id) downloadAhead(ref, next);
    if (next.id != from?.id && m['failed'] != true) unawaited(_keepTexts(next));
    if (read) _learnPace(m);
    _count(m, reading: read && !looking);
    at = m;
    row = next;
    if (!auto) _saveTimer?.cancel();
    if (!(_saveTimer?.isActive ?? false)) {
      _saveTimer = Timer(const Duration(seconds: 1), save);
    }
  }

  void voiceLeft(Chapter row, Map<String, dynamic> place) {
    if (voiceAway) return;
    _saveTimer?.cancel();
    at = null;
    this.row = row;
    voiceStopped = place;
  }

  Future<void> _keepTexts(Chapter row) async {
    if (!book.web || book.reading.incognitoMode) return;
    final texts = book.webTexts;
    final from = book.rows.indexWhere((r) => r.id == row.id);
    if (from < 0) return;
    for (final chapter in book.rows.skip(from).take(2)) {
      try {
        await ChapterCache().keepText(chapter, await texts.of(chapter));
      } catch (_) {
        return;
      }
    }
  }

  void _learnPace(Map<String, dynamic> m) {
    final f = fractionOf(m);
    final total = ((m['location'] as Map?)?['total'] as num?)?.toDouble() ?? 0;
    final now = DateTime.now();
    final from = _paceFrom;
    _paceFrom = (at: now, f: f);
    if (from == null || total <= 0) return;
    final options = ref.read(bookReaderOptionsProvider);
    options.pace = learnPace(
      options.pace,
      (f - from.f) * total * 1500,
      now.difference(from.at).inMilliseconds / 1000,
    );
  }

  void _count(Map<String, dynamic> m, {required bool reading}) {
    final from = at;
    final now = DateTime.now();
    final shownAt = _shownAt;
    _shownAt = now;
    if (!reading || from == null || shownAt == null) return;
    num number(Map<String, dynamic> map, String key) => map[key] as num? ?? 0;
    final span = number(from, 'span');
    if (span <= 0) return;
    final screens = (number(m, 'start') - number(from, 'start')) / span;
    if (screens <= 0 || screens > 3) return;
    final share = screens > 1 ? 1.0 : screens.toDouble();
    final characters = (number(from, 'characters') * share).round();
    final words = (number(from, 'words') * share).round();
    final length = characters + words * 5;
    final minutes = now.difference(shownAt).inMilliseconds / 60000;
    if (length > 6000 * minutes) return;
    _characters += characters;
    _words += words;
  }

  void markRead(Chapter row) {
    final id = row.id;
    if (book.reading.incognitoMode || id == null) return;
    _finished.add(id);
    finishChapter(ref, row, web: book.web);
  }

  void finishBook() {
    if (book.web) return markRead(book.rows.last);
    if (book.reading.incognitoMode) return;
    for (final row in book.rows.take(book.rows.length - 1)) {
      final id = row.id;
      if (id == null) continue;
      _finished.add(id);
      writeChapter(
        row,
        (c) => c
          ..isRead = true
          ..lastPageRead = '1'
          ..position = null,
      );
    }
    markRead(book.rows.last);
  }

  void save() {
    _saveTimer?.cancel();
    final at = this.at;
    final row = this.row;
    if (at == null || row == null || book.reading.incognitoMode) return;
    if (at['failed'] == true || visit != null || _left.overtaken(row, _here)) {
      return;
    }
    if (_historyRow?.id != row.id) {
      _historyRow = row;
      final written = book.reading.setHistoryUpdate(of: row);
      unawaited(_left.saved(row, _here, written: written));
    }
    final cfi = at['stored'] ?? at['cfi'];
    if (cfi is! String || cfi.isEmpty || _finished.contains(row.id)) return;
    final info = book.info;
    final index = (at['index'] as num?)?.toInt() ?? -1;
    final section = index >= 0 && index < (info?.sectionIds.length ?? 0)
        ? info!.sectionIds[index]
        : null;
    final spoken = !voiceAway && _voice.row?.id == row.id
        ? _voice.place
        : stoppedAt?.chapterId == row.id
        ? stoppedAt?.place
        : null;
    final position = jsonEncode({
      'cfi': cfi,
      'spoken': ?spoken,
      'f': at['fraction'],
      if (at['printPage'] != null) 'page': at['printPage'],
      // A new edition may shift the section numbers in a CFI
      if (!book.web && section != null) 'section': section,
    });
    final own = book.web || section == row.url && section != null;
    final sectionAt = (at['sectionFraction'] as num?)?.toDouble() ?? 0;
    final later = own || info?.linear.elementAtOrNull(index) == false
        ? null
        : fractionInLaterFile(
            row,
            section: index,
            at: (at['start'] as num?)?.toDouble() ?? 0,
            rows: book.rowOfSection,
            sectionIds: info?.sectionIds ?? const [],
            starts: info?.starts ?? const [],
          );
    writeChapter(row, (c) {
      c.position = position;
      if (own) keepFraction(c, sectionAt);
      if (later != null && c.isRead == true) keepFraction(c, later);
    });
    unawaited(_left.saved(row, _here));
  }

  void addReadingTime({bool always = false}) {
    final seconds = _stopwatch.elapsed.inSeconds;
    final row = visit != null
        ? _historyRow
        : (at?['failed'] == true ? _historyRow : this.row) ?? book.opened;
    final glance = row != null && _left.glanced(row, _here, seconds);
    if (seconds == 0 && !always) return;
    _stopwatch.reset();
    if (row == null) return;
    if (_left.overtaken(row, _here)) return;
    _historyRow = row;
    final written = book.reading.setHistoryUpdate(
      elapsedSeconds: seconds,
      of: row,
      glance: glance,
      characters: _characters,
      words: _words,
    );
    _characters = _words = 0;
    unawaited(_left.saved(row, _here, written: written));
  }

  void pause() => _stopwatch.stop();

  void resume() => _stopwatch.start();
}
