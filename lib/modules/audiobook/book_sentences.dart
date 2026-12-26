import 'dart:isolate';

import 'package:mangayomi/modules/book_reader/section_text.dart';
import 'package:mangayomi/modules/lookup/wiktionary.dart';
import 'package:mangayomi/modules/read_aloud/sentences.dart';
import 'package:mangayomi/services/book_voice/line_up.dart';
import 'package:mangayomi/services/local_books/epub_structure.dart';
import 'package:mangayomi/services/local_books/local_file_classifier.dart';
import 'package:mangayomi/services/local_books/txt_book.dart';
import 'package:mangayomi/utils/chinese.dart';
import 'package:mangayomi/utils/error_toast.dart';

typedef ReadBook = ({
  List<BookSentence> sentences,
  String language,
  bool traditional,
});

Future<ReadBook?> readBookSentences(String path) async {
  try {
    return await _inIsolate(path);
  } catch (error, stack) {
    recordError(error, stack: stack, source: 'book_text');
    return null;
  }
}

/// Top level so the isolate is only sent the path
Future<ReadBook?> _inIsolate(String path) => Isolate.run(() => _read(path));

final _contents = RegExp(r'''epub:type\s*=\s*["'][^"']*\btoc\b''');

ReadBook? _read(String path) {
  final sentences = <BookSentence>[];
  var paragraph = 0;
  void add(String text) {
    final starts = sentenceStarts(text);
    for (final (i, start) in starts.indexed) {
      final end = i + 1 < starts.length ? starts[i + 1] : text.length;
      final said = text.substring(start, end).trim();
      if (said.isNotEmpty) {
        sentences.add((text: said, paragraph: paragraph));
      }
    }
    paragraph++;
  }

  var language = '';
  if (isTxtFile(path)) {
    final book = readTxt(path);
    language = book.language;
    for (final section in book.sections) {
      if (section.title case final title?) add(title);
      section.paragraphs.forEach(add);
    }
  } else {
    final book = readEpubStructure(path);
    language = book.language;
    for (final item in book.spine) {
      if (!item.linear) continue;
      final html = readEpubEntryText(path, item.path);
      if (html == null || _contents.hasMatch(html)) continue;
      SectionText(html).paragraphs.forEach(add);
    }
  }
  if (sentences.isEmpty) return null;
  final sample = sentences.take(200).map((s) => s.text).join(' ');
  final (:traditional, :simplified) = scriptsIn(sample);
  return (
    sentences: sentences,
    language: _listenedLanguage(language, sample),
    traditional: traditional > simplified,
  );
}

String _listenedLanguage(String declared, String text) {
  final language = bookLanguage(declared);
  if (language.isEmpty) return _languageOf(text);
  return language == baseLanguage(declared) ? declared : language;
}

String _languageOf(String text) => RegExp(r'[\u3040-\u30ff]').hasMatch(text)
    ? 'ja'
    : RegExp(r'[\uac00-\ud7af]').hasMatch(text)
    ? 'ko'
    : guessLanguage(text);
