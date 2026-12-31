import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/book_reader/book_way_back.dart';
import 'package:mangayomi/modules/book_reader/open_book.dart';
import 'package:mangayomi/modules/widgets/go_to_field.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/chapter_order.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:shiori/shiori.dart';

void showBookGoTo(
  BuildContext context, {
  required OpenBook book,
  required BookWayBack moves,
  required Map<String, dynamic>? at,
}) => unawaited(
  showShioriSheet<void>(
    context,
    title: context.l10n.book_jump_title,
    useRootNavigator: false,
    builder: (_) => BookGoTo(book: book, moves: moves, at: at),
  ),
);

class BookGoTo extends StatefulWidget {
  const BookGoTo({
    super.key,
    required this.book,
    required this.moves,
    required this.at,
  });

  final OpenBook book;
  final BookWayBack moves;

  final Map<String, dynamic>? at;

  @override
  State<BookGoTo> createState() => _GoToState();
}

class _GoToState extends State<BookGoTo> {
  var _percent = false;

  late final _numbered = _numberedChapters();

  ({double first, double last, int? season})? _numberedChapters() {
    final book = widget.book;
    if (!book.web) return null;
    final title = book.manga.name ?? '';
    final recognition = ChapterRecognition();
    final section = widget.at?['index'] as int? ?? 0;
    final season = seasonAmong(
      seasonsOf(title, book.rows),
      recognition
          .seasonAndNumberOf(
            title,
            book.rows[section.clamp(0, book.rows.length - 1)],
          )
          .$1,
    );
    double? first, last;
    for (final row in book.rows) {
      final number = recognition.seasonAndNumberOf(title, row).$2;
      if (number == null || number >= ChapterRecognition.largestChapterNumber) {
        continue;
      }
      first = min(number, first ?? number);
      last = max(number, last ?? number);
    }
    return first == null ? null : (first: first, last: last!, season: season);
  }

  static String _figure(double n) => '$n'.replaceFirst(RegExp(r'\.0$'), '');

  String get _last =>
      widget.book.webChapters?.toString() ??
      widget.book.info?.lastPage ??
      '${(widget.at?['location'] as Map?)?['total'] ?? ''}';

  (String, Object)? _place(String typed) {
    if (_percent || typed.endsWith('%')) {
      final n = double.tryParse(
        typed.replaceAll('%', '').replaceAll(',', '.').trim(),
      );
      return n == null || n < 0 || n > 100 ? null : ('goToFraction', n / 100);
    }
    if (_numbered case final numbered?) {
      final number = double.tryParse(typed.replaceAll(',', '.'));
      if (number == null || number < numbered.first || number > numbered.last) {
        return null;
      }
      final book = widget.book;
      final found = nearestChapter(
        book.manga.name ?? '',
        book.rows,
        number,
        season: numbered.season,
      );
      return found == null
          ? null
          : ('goTo', '${book.rows.indexOf(found.chapter)}');
    }
    final n = int.tryParse(typed);
    final last = int.tryParse(_last);
    if (n != null && (n < 1 || last != null && n > last)) return null;
    if (widget.book.web) return n == null ? null : ('goTo', '${n - 1}');
    final printed = widget.book.info?.lastPage != null;
    if (typed.isEmpty || n == null && !printed) return null;
    return ('goToPage', typed);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final web = widget.book.web;
    return GoToField<(String, Object)>(
      key: ValueKey(_percent),
      label: _percent
          ? '0 – 100'
          : _numbered != null
          ? '${_figure(_numbered.first)} – ${_figure(_numbered.last)}'
          : _last.isEmpty
          ? null
          : '1 – $_last',
      suffix: _percent ? '%' : null,
      keyboard: !_percent && !web && widget.book.info?.lastPage != null
          ? TextInputType.text
          : !_percent && _numbered != null
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.number,
      read: _place,
      onGo: (place) {
        Navigator.pop(context);
        unawaited(widget.moves.jump(place.$1, [place.$2]));
      },
      above: ShioriSegmentedControl<bool>(
        segments: [
          ShioriSegment(
            value: false,
            label: web ? l10n.book_jump_chapter : l10n.book_jump_page,
          ),
          ShioriSegment(value: true, label: l10n.book_jump_percent),
        ],
        selected: _percent,
        onSelected: (v) => setState(() => _percent = v),
      ),
    );
  }
}
