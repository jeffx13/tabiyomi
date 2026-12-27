library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/services/book_voice/line_up.dart';
import 'package:mangayomi/services/local_books/audio_tags.dart';
import 'package:mangayomi/services/local_books/local_directory_access.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/utils/chapter_marks.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:path/path.dart' as p;

typedef BookText = ({String source, List<Sentence> sentences});

typedef ListenBook = ({
  String name,
  String language,
  List<BookSentence> sentences,
});

class BookVoice extends ChangeNotifier {
  static final instance = BookVoice();

  Directory? get directory => _directory;
  Directory? _directory;
  set directory(Directory? value) {
    _directory = value;
    _marks.clear();
    _texts.clear();
    _books.clear();
    _heard.clear();
    _words.clear();
  }

  final _marks = <int, Map<String, dynamic>>{};
  final _texts = <int, Map<String, dynamic>>{};
  final _books = <int, Map<String, dynamic>>{};
  final _heard = <int, Map<String, dynamic>>{};

  final _words = <int, List<HeardWord>>{};

  static String _keyOf(Chapter file) => switch (file.archivePath) {
    final path? when path.isNotEmpty => path,
    _ => file.url ?? '',
  };

  File? _file(int title, String kind) {
    final directory = _directory;
    return directory == null
        ? null
        : File(p.join(directory.path, '$title.$kind.json'));
  }

  Map<String, dynamic> _read(
    Map<int, Map<String, dynamic>> cache,
    int title,
    String kind,
  ) => cache[title] ??= () {
    try {
      final file = _file(title, kind);
      if (file != null && file.existsSync()) {
        return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      }
    } catch (error, stack) {
      recordError(error, stack: stack, source: 'book_voice');
    }
    return <String, dynamic>{};
  }();

  void _write(Map<int, Map<String, dynamic>> cache, int title, String kind) {
    final file = _file(title, kind);
    if (file != null) {
      try {
        file.parent.createSync(recursive: true);
        File('${file.path}.tmp')
          ..writeAsStringSync(jsonEncode(cache[title]), flush: true)
          ..renameSync(file.path);
      } catch (error, stack) {
        recordError(error, stack: stack, source: 'book_voice');
      }
    }
    notifyListeners();
  }

  Map<String, dynamic>? _entry(Map<String, dynamic> all, Chapter file) {
    final entry = all[_keyOf(file)];
    return entry is Map<String, dynamic> &&
            _isOf(entry['stamp'], file.fileStamp ?? '')
        ? entry
        : null;
  }

  /// '' is an iCloud file not downloaded yet, not a changed file
  static bool _isOf(Object? stamp, String now) => stamp == '' || stamp == now;

  List<ChapterMark>? marks(Chapter file) {
    final entry = _entry(_read(_marks, file.mangaId!, 'marks'), file);
    return entry == null
        ? null
        : [
            for (final mark in entry['marks'] as List)
              (mark[0] as String, mark[1] as int),
          ];
  }

  void keepMarks(Map<Chapter, List<ChapterMark>> files) {
    if (files.isEmpty) return;
    final title = files.keys.first.mangaId!;
    final all = _read(_marks, title, 'marks');
    var changed = false;
    for (final MapEntry(key: file, value: found) in files.entries) {
      final entry = <String, dynamic>{
        'stamp': file.fileStamp ?? '',
        'marks': [
          for (final (name, start) in found) [name, start],
        ],
      };
      if (jsonEncode(all[_keyOf(file)]) == jsonEncode(entry)) continue;
      all[_keyOf(file)] = entry;
      changed = true;
    }
    if (changed) _write(_marks, title, 'marks');
  }

  Future<void> readMarks(List<Chapter> files) async {
    final found = <Chapter, List<ChapterMark>>{};
    for (final file in files) {
      final path = file.archivePath ?? '';
      if (path.isEmpty || marks(file) != null) continue;
      try {
        final at = File(await resolveLocalArchivePath(path));
        if (LocalDirectoryAccess.notDownloaded.contains(at.path) ||
            !await at.exists()) {
          continue;
        }
        final tags = await readAudioTags(at, picture: false);
        if (tags.duration != null) found[file] = tags.chapters;
      } catch (error, stack) {
        recordError(error, stack: stack, source: 'book_voice');
      }
    }
    keepMarks(found);
  }

  ({BookText? text, bool removed}) text(Chapter file) {
    final entry = _entry(_read(_texts, file.mangaId!, 'text'), file);
    final lines = entry?['lines'] as List?;
    return (
      text: lines == null
          ? null
          : (
              source: entry!['source'] as String,
              sentences: [
                for (final line in lines)
                  (
                    start: line[0] as int,
                    end: line[1] as int,
                    text: line[2] as String,
                    paragraph: line[3] as int,
                  ),
              ],
            ),
      removed: entry != null && lines == null,
    );
  }

  void keepText(Chapter file, BookText? text, {bool listened = false}) {
    _read(_texts, file.mangaId!, 'text')[_keyOf(file)] = <String, dynamic>{
      'stamp': file.fileStamp ?? '',
      if (listened) 'listened': true,
      if (text != null) ...{
        'source': text.source,
        'lines': [
          for (final s in text.sentences) [s.start, s.end, s.text, s.paragraph],
        ],
      },
    };
    _write(_texts, file.mangaId!, 'text');
  }

  bool hasBook(int title) => _read(_books, title, 'book')['sentences'] != null;

  ListenBook? book(int title) {
    final kept = _read(_books, title, 'book');
    final sentences = kept['sentences'] as List?;
    return sentences == null
        ? null
        : (
            name: kept['name'] as String,
            language: kept['language'] as String,
            sentences: [
              for (final s in sentences)
                (text: s[0] as String, paragraph: s[1] as int),
            ],
          );
  }

  void keepBook(int title, ListenBook? book) {
    final texts = _read(_texts, title, 'text');
    final before = texts.length;
    texts.removeWhere(
      (_, entry) => book != null || (entry as Map)['listened'] == true,
    );
    if (texts.length != before) _write(_texts, title, 'text');
    _heard.remove(title);
    _delete(title, 'heard');
    _delete(title, 'words');
    if (book == null) {
      _books.remove(title);
      _delete(title, 'book');
      notifyListeners();
      return;
    }
    _books[title] = {
      'name': book.name,
      'language': book.language,
      'sentences': [
        for (final s in book.sentences) [s.text, s.paragraph],
      ],
    };
    _write(_books, title, 'book');
  }

  List<(int, int)> spans(Chapter file) {
    final entry = _entry(_read(_heard, file.mangaId!, 'heard'), file);
    return [
      for (final s in (entry?['spans'] as List?) ?? const [])
        (s[0] as int, s[1] as int),
    ];
  }

  void keepSpans(Chapter file, List<(int, int)> spans) {
    _read(_heard, file.mangaId!, 'heard')[_keyOf(file)] = <String, dynamic>{
      'stamp': file.fileStamp ?? '',
      'spans': [
        for (final (from, to) in spans) [from, to],
      ],
    };
    _write(_heard, file.mangaId!, 'heard');
  }

  Future<List<Sentence>> lineUpHeard(
    Chapter file, {
    required (int, int) stretch,
    required List<HeardWord> said,
    required List<BookSentence> book,
    required bool whole,
  }) async {
    final id = file.id!;
    final path = _file(file.mangaId!, 'words')?.path;
    final (sentences, kept) = await _lineUpHeard(
      path: path,
      id: '$id',
      stamp: file.fileStamp ?? '',
      before: _words[id] ?? const [],
      heard: spans(file),
      stretch: stretch,
      said: said,
      book: book,
      whole: whole,
    );
    path == null ? _words[id] = kept : _words.remove(id);
    return sentences;
  }

  double listened(int title) {
    final all = _read(_heard, title, 'heard');
    if (all['finished'] == true) return 1;
    final total = all['total'] as int? ?? 0;
    if (total <= 0) return 0;
    var done = 0;
    for (final entry in all.values) {
      if (entry is! Map || entry['away'] == true) continue;
      for (final s in entry['spans'] as List) {
        done += (s[1] as int) - (s[0] as int);
      }
    }
    return (done / total).clamp(0, 1).toDouble();
  }

  void keepTotal(int title, Duration total, Iterable<Chapter> files) {
    final all = _read(_heard, title, 'heard');
    final stamps = {for (final f in files) _keyOf(f): f.fileStamp ?? ''};
    var same = all['total'] == total.inMilliseconds && all['finished'] != true;
    for (final entry in all.entries) {
      final heard = entry.value;
      if (heard is! Map) continue;
      final stamp = stamps[entry.key];
      final away = stamp == null || !_isOf(heard['stamp'], stamp);
      if (away == (heard['away'] == true)) continue;
      away ? heard['away'] = true : heard.remove('away');
      same = false;
    }
    if (same) return;
    all['total'] = total.inMilliseconds;
    all.remove('finished');
    _write(_heard, title, 'heard');
  }

  void keepFinished(int title) {
    final all = _read(_heard, title, 'heard');
    if (all['finished'] == true) return;
    all['finished'] = true;
    _write(_heard, title, 'heard');
  }

  bool stopped(int title) => _read(_heard, title, 'heard')['stopped'] == true;

  void keepStopped(int title, bool stopped) {
    final all = _read(_heard, title, 'heard');
    if ((all['stopped'] == true) == stopped) return;
    stopped ? all['stopped'] = true : all.remove('stopped');
    _write(_heard, title, 'heard');
  }

  void moved(int title, String from, String to) {
    if (from == to) return;
    for (final (cache, kind) in [
      (_marks, 'marks'),
      (_texts, 'text'),
      (_heard, 'heard'),
    ]) {
      final all = _read(cache, title, kind);
      final entry = all.remove(from);
      if (entry == null) continue;
      all[to] = entry;
      _write(cache, title, kind);
    }
  }

  void _delete(int title, String kind) {
    try {
      final file = _file(title, kind);
      if (file != null && file.existsSync()) file.deleteSync();
    } catch (error, stack) {
      recordError(error, stack: stack, source: 'book_voice');
    }
  }

  void forget(int title) {
    for (final cache in [_marks, _texts, _books, _heard]) {
      cache.remove(title);
    }
    for (final kind in const ['marks', 'text', 'book', 'heard', 'words']) {
      _delete(title, kind);
    }
    notifyListeners();
  }
}

/// Top level, so the isolate only gets the arguments
Future<(List<Sentence>, List<HeardWord>)> _lineUpHeard({
  required String? path,
  required String id,
  required String stamp,
  required List<HeardWord> before,
  required List<(int, int)> heard,
  required (int, int) stretch,
  required List<HeardWord> said,
  required List<BookSentence> book,
  required bool whole,
}) => Isolate.run(() {
  final file = path == null ? null : File(path);
  var all = <String, dynamic>{};
  var kept = before;
  if (file != null && file.existsSync()) {
    try {
      all = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    } on FormatException {
    }
    final entry = all[id];
    if (entry is Map && BookVoice._isOf(entry['stamp'], stamp)) {
      kept = [
        for (final w in entry['words'] as List)
          (text: w[0] as String, from: w[1] as int, to: w[2] as int),
      ];
    }
  }
  final words = [
    for (final w in kept)
      if ((w.from < stretch.$1 || w.from >= stretch.$2) &&
          heard.any((s) => w.from >= s.$1 && w.from <= s.$2))
        w,
    ...said,
  ]..sort((a, b) => a.from - b.from);
  final sentences = lineUp(book, words);
  if (file != null) {
    if (whole) {
      all.remove(id);
    } else {
      all[id] = {
        'stamp': stamp,
        'words': [
          for (final w in words) [w.text, w.from, w.to],
        ],
      };
    }
    file.parent.createSync(recursive: true);
    File('${file.path}.tmp')
      ..writeAsStringSync(jsonEncode(all), flush: true)
      ..renameSync(file.path);
  }
  return (sentences, path == null && !whole ? words : const <HeardWord>[]);
});
