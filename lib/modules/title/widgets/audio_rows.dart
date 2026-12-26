library;

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/services/book_voice/book_voice.dart';
import 'package:mangayomi/utils/chapter_marks.dart';

typedef AudioPart = ({
  int index,
  String title,
  Duration start,
  Duration end,
  bool heard,

  Duration? at,
});

typedef AudioRow = ({Chapter file, AudioPart? part});

const _end = Duration(seconds: 5);

Duration _milliseconds(String? text) =>
    Duration(milliseconds: int.tryParse(text ?? '') ?? 0);

List<AudioPart> audioParts(
  Chapter file, {
  required bool here,
  required String Function(List<ChapterMark> marks, int index) name,
}) {
  final marks = BookVoice.instance.marks(file);
  if (marks == null || marks.length < 2) return const [];
  final read = file.isRead ?? false;
  final place = _milliseconds(file.lastPageRead);
  final length = _milliseconds(file.duration);
  final current = here && place > const Duration(seconds: 1)
      ? chapterAt(marks, place)
      : null;
  return [
    for (var i = 0; i < marks.length; i++)
      () {
        final (start, end) = chapterSpan(marks, i, length);
        return (
          index: i,
          title: name(marks, i),
          start: start,
          end: end > start ? end : start,
          heard: i != current && (read || end > start && place >= end - _end),
          at: i == current ? place : null,
        );
      }(),
  ];
}

List<AudioRow> audioRows(
  List<Chapter> files, {
  required int of,
  required int? here,
  required bool descending,
  required bool unheardOnly,
  required String Function(List<ChapterMark> marks, int index) name,
}) {
  final rows = <AudioRow>[];
  for (final file in files) {
    final parts = audioParts(file, here: file.id == here, name: name);
    if (parts.isEmpty || of > 1) rows.add((file: file, part: null));
    for (final part in descending ? parts.reversed : parts) {
      if (unheardOnly && part.heard) continue;
      rows.add((file: file, part: part));
    }
  }
  return rows;
}

({Duration heard, Duration whole})? audioHeard(Iterable<Chapter> files) {
  var heard = Duration.zero, whole = Duration.zero;
  for (final file in files) {
    final length = _milliseconds(file.duration);
    if (length <= Duration.zero) return null;
    whole += length;
    final place = _milliseconds(file.lastPageRead);
    heard += (file.isRead ?? false)
        ? length
        : place > length
        ? length
        : place;
  }
  return (heard: heard, whole: whole);
}
