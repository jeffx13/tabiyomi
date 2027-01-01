import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/models/book_annotation.dart';
import 'package:mangayomi/models/chapter.dart';

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/book_reader/book_keeper.dart';
import 'package:mangayomi/modules/book_reader/book_page.dart';
import 'package:mangayomi/modules/book_reader/book_themes.dart';
import 'package:mangayomi/modules/book_reader/open_book.dart';
import 'package:mangayomi/modules/widgets/note_sheet.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/modules/reader_common/chapter_finished.dart';

typedef BookMark = ({
  BookAnnotation note,
  Chapter row,
  int at,

  /// Null for chapters hidden by the filters
  int? index,
});

class BookNotes {
  BookNotes(
    this.book,
    this.keeper,
    this.page,
    this.context, {
    required this.changed,
  });

  final OpenBook book;
  final BookKeeper keeper;
  final BookPage page;
  final BuildContext context;
  final VoidCallback changed;

  bool _toldIncognito = false;

  final removedInList = <String, BookMark>{};

  VoidCallback? _closeUndo;

  late final _index = {for (final (i, row) in book.rows.indexed) row.id: i};

  late final List<Chapter> _rows = [
    if (book.web)
      for (final c in book.manga.chaptersInOrder())
        switch (_index[c.id]) {
          final i? => book.rows[i],
          null => c,
        }
    else
      ...book.rows,
  ];

  List<BookMark> get all => [
    for (final (i, row) in _rows.indexed)
      for (final a in decodeAnnotations(row.annotations))
        if (!a.deleted) (note: a, row: row, at: i, index: _index[row.id]),
  ];

  void store(Map<String, dynamic> a) {
    if (book.reading.incognitoMode) {
      if (!_toldIncognito && a['deleted'] != true && context.mounted) {
        _toldIncognito = true;
        botToast(context.l10n.book_incognito_not_saved, second: 3);
      }
      return;
    }
    final note = BookAnnotation.fromJson(a);
    final row =
        _rows.firstWhereOrNull(
          (r) => decodeAnnotations(r.annotations).any((x) => x.id == note.id),
        ) ??
        keeper.rowAt((a['index'] as num?)?.toInt());
    writeChapter(row, (c) {
      final list = decodeAnnotations(c.annotations)
        ..removeWhere((x) => x.id == note.id);
      c.annotations = encodeAnnotations([...list, note]);
    });
    if (context.mounted) changed();
  }

  void restore(Map<String, dynamic> a) {
    if (!context.mounted) return;
    final back = {
      ...a,
      'deleted': false,
      'updated': DateTime.now().millisecondsSinceEpoch,
    };
    store(back);
    unawaited(page.call('addAnnotation', [back]));
  }

  void remove(BookAnnotation a, int? index) {
    store({
      ...a.asDeleted(DateTime.now().millisecondsSinceEpoch).toJson(),
      'index': index,
    });
    unawaited(page.call('removeAnnotation', [a.id]));
  }

  void offerUndo(Map<String, dynamic> a) {
    final l10n = context.l10n;
    _closeUndo = botToast(
      l10n.book_highlight_deleted,
      tone: ShioriToastTone.success,
      actions: [ShioriToastAction(l10n.undo, () => restore(a))],
    );
  }

  Future<void> edit(Map<String, dynamic> a) async {
    final text = await editNote(
      context,
      text: '${a['text'] ?? ''}',
      note: '${a['note'] ?? ''}',
      color: highlightColors[a['color']] ?? highlightColors['yellow']!,
    );
    if (text == null) return;
    final next = {
      ...a,
      'note': text,
      'updated': DateTime.now().millisecondsSinceEpoch,
    };
    store(next);
    await page.call('addAnnotation', [next]);
  }

  void close() => _closeUndo?.call();
}
