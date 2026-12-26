import 'dart:async';

import 'package:mangayomi/modules/lookup/ask_answerers.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/modules/book_reader/book_keeper.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/book_reader/paragraph_translations.dart';
import 'package:mangayomi/modules/book_reader/open_book.dart';
import 'package:mangayomi/modules/lookup/lookup_texts.dart';
import 'package:mangayomi/modules/lookup/translate_language.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/lookup/translations.dart'
    show TranslateFailure;
import 'package:mangayomi/utils/log/logger.dart';

class BookTranslator {
  BookTranslator(this.book, this.keeper, this.context, this.ref);

  final OpenBook book;
  final BookKeeper keeper;
  final BuildContext context;
  final WidgetRef ref;

  bool _told = false;

  (String, String)? _asked;

  var _left = Completer<void>();

  void stop() {
    _left.complete();
    _left = Completer<void>();
  }

  static String _serviceOf(BookReaderOptions o) =>
      o.translator == 'ai' ? 'ai ${askConfig(o)?.model ?? ''}' : o.translator;

  Map<String, Object>? forPage(BookReaderOptions o) {
    final (by, lang) = (_serviceOf(o), translateTarget(o));
    final asked = o.translateParagraphs ? (by, lang) : null;
    if (asked != _asked) {
      stop();
      _told = false;
      _asked = asked;
    }
    if (asked == null) return null;
    return {
      'lang': lang,
      'by': by,
      'ahead': o.translator == 'google' || o.translator == 'apple' ? 2 : 1,
    };
  }

  void toggle() => ref
      .read(bookReaderOptionsProvider.notifier)
      .setFor(
        book.lookKey,
        (o) => o.translateParagraphs = !o.translateParagraphs,
      );

  Future<Map<String, Object>> answer(Map<String, dynamic> m) async {
    final options = ref.read(bookReaderOptionsProvider);
    final index = (m['index'] as num).toInt();
    final lines = (m['lines'] as List).cast<String>();
    final by = options.translator;
    final target = translateTarget(options);
    final declared = (book.web ? book.manga.lang : book.info?.language) ?? '';
    final lang = const {'und', 'mul', 'all'}.contains(declared) ? '' : declared;
    final row = keeper.rowAt(index).id;
    final file = await translationsFile(
      book.manga.id!,
      book.web
          ? '$row'
          : '$row/${book.info?.sectionIds.elementAtOrNull(index)}',
      target,
      by: _serviceOf(options),
    );
    final saved = await readTranslations(file);
    final done = {for (final line in lines) line: ?saved[line]};
    var failed = const <String>[];
    if (m['cached'] != true && done.length < lines.length) {
      final result = await translateParagraphLines(
        [
          for (final line in lines)
            if (!done.containsKey(line)) line,
        ],
        by: by,
        lang: lang,
        target: target,
        o: options,
        stop: _left.future,
      );
      done.addAll(result.done);
      if (result.done.isNotEmpty && !book.reading.incognitoMode) {
        await saveTranslations(file, result.done);
      }
      failed = [
        for (final line in lines)
          if (!done.containsKey(line)) line,
      ];
      if (result.failure case final failure? when failure.kind != 'stopped') {
        _sayFailed(failure, lang: lang, target: target);
      } else {
        _told = false;
      }
    }
    return {
      'done': [
        for (final MapEntry(:key, :value) in done.entries) [key, value],
      ],
      'failed': failed,
    };
  }

  void _sayFailed(
    TranslateFailure failure, {
    required String lang,
    required String target,
  }) {
    AppLogger.log('book reader: $failure', logLevel: LogLevel.warning);
    if (_told || !context.mounted) return;
    _told = true;
    final from = failure.source.isNotEmpty ? failure.source : lang;
    botToast(
      failureText(
        context,
        failure,
        name: translatorLabel(
          context,
          failure.by,
          ref.read(bookReaderOptionsProvider),
        ),
        pair:
            '${languageName(from.isEmpty ? 'en' : from)} → '
            '${languageName(target)}',
        target: languageName(target),
      ),
      second: 4,
    );
  }
}
