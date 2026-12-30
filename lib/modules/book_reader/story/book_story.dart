import 'dart:async';
import 'dart:isolate';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/book_reader/book_page.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/book_reader/open_book.dart';
import 'package:mangayomi/modules/book_reader/section_text.dart';
import 'package:mangayomi/modules/book_reader/story/story_sheet.dart';
import 'package:mangayomi/modules/book_reader/story/story_summaries.dart';
import 'package:mangayomi/modules/book_reader/story/story_text.dart';
import 'package:mangayomi/modules/lookup/ask_answerers.dart';
import 'package:mangayomi/modules/read_aloud/novel_tts_service.dart';
import 'package:mangayomi/providers/learning_provider.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/services/web_chapter_files.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

typedef StoryUpTo = ({
  List<StorySection> sections,

  List<double> starts,
  List<StoryChapter> chapters,
  List<StoryPart> parts,
  Map<String, dynamic> end,
  int section,
  int offset,
  String? chapter,

  bool whole,

  List<Chapter>? rows,
});

class BookStory {
  BookStory(
    this.book,
    this.page,
    this.context,
    this.ref, {
    required this.changed,
    required this.findPlaces,
    required this.lastRead,
  });

  final OpenBook book;
  final BookPage page;
  final BuildContext context;
  final WidgetRef ref;
  final VoidCallback changed;

  final void Function(String name, Map<String, dynamic> upTo) findPlaces;

  final DateTime? lastRead;

  bool offered = false;

  bool _device = false;
  bool _opened = false;

  static DateTime? readBefore(OpenBook book) {
    final date = int.tryParse(
      historyRepository.findFirstByMangaId(book.manga.id)?.date ?? '',
    );
    return date == null ? null : DateTime.fromMillisecondsSinceEpoch(date);
  }

  bool get on =>
      ref.read(learningProvider).askStory &&
      (_device || askServiceId(ref.read(bookReaderOptionsProvider)).isNotEmpty);

  int get weeksAway {
    final last = lastRead;
    final days = last == null ? 0 : DateTime.now().difference(last).inDays;
    return days < 14 ? 0 : days ~/ 7;
  }

  Future<void> opened() async {
    if (_opened || !ref.read(learningProvider).askStory) return;
    _opened = true;
    _device = await deviceModelState() == 'available';
    if (!context.mounted) return;
    offered = on && weeksAway > 0;
    changed();
  }

  void turned() => offered = false;

  void drop() {
    offered = false;
    changed();
  }

  void showStory() => _show(null);

  void showWho(String name) => _show(name);

  void _show(String? name) {
    offered = false;
    changed();
    final voice = NovelTtsService.instance..wait();
    unawaited(showStorySheet(context, this, name).then((_) => voice.goOn()));
  }

  Future<StoryUpTo?> upTo() async {
    final got = await page.ask('storyText', [book.web]);
    final info = book.info;
    if (got is! Map || info == null) return null;
    final index = (got['index'] as num).toInt();
    final here = book.web ? book.rows[index] : null;
    final rows = here == null
        ? null
        : book.manga.wholeReadingOrder(current: here);
    final section = rows?.indexWhere((c) => c.id == here!.id) ?? index;
    final earlier = rows == null ? null : await _textOf(rows.take(section));
    final sections = [
      ...?earlier,
      for (final s in (got['sections'] as List).cast<List>())
        (
          section: rows == null ? (s[0] as num).toInt() : section,
          text: s[1] as String,
          length: (s[2] as num).toInt(),
        ),
    ];
    final starts = rows == null
        ? info.starts
        : [for (var i = 0; i <= rows.length; i++) i / rows.length];
    final chapters = rows == null
        ? storyChapters(info.ticks)
        : [for (final (i, c) in rows.indexed) (f: starts[i], name: c.name!)];
    final parts = storyParts(sections, starts, chapters);
    if (parts.isEmpty) return null;
    return (
      sections: sections,
      starts: starts,
      chapters: chapters,
      parts: parts,
      end: {'index': index, 'cfi': got['cfi']},
      section: section,
      offset: sections.lastOrNull?.text.length ?? 0,
      chapter: parts.last.chapter,
      whole: earlier == null || earlier.length == section,
      rows: rows,
    );
  }

  Future<StorySummary?> toldBefore(StoryUpTo upTo, String language) async {
    final told = await _told(upTo, language);
    return told == null || isPast(told, upTo.section, upTo.offset)
        ? null
        : told;
  }

  Future<StorySummary?> _told(StoryUpTo upTo, String language) async {
    final kept = await StorySummaries.of(book.storyKey, language);
    if (kept == null) return null;
    final section =
        upTo.rows?.indexWhere((c) => c.id == kept.section) ?? kept.section;
    return section < 0
        ? null
        : (section: section, offset: kept.offset, text: kept.text);
  }

  Future<void> keepTold(StoryUpTo upTo, String language, String text) async {
    if (book.reading.incognitoMode) return;
    final had = await _told(upTo, language);
    if (had != null && isPast(had, upTo.section, upTo.offset)) return;
    await StorySummaries.keep(book.storyKey, language, (
      section: upTo.rows?[upTo.section].id ?? upTo.section,
      offset: upTo.offset,
      text: text,
    ));
  }

  Future<List<StorySection>> _textOf(Iterable<Chapter> rows) async {
    final found = <int>[];
    final pages = <String>[];
    final cache = ChapterCache();
    final downloaded = downloadRepository.getDownloadedIdsAmong([
      for (final row in rows) row.id!,
    ]);
    for (final (i, row) in rows.indexed) {
      final folder = downloaded.contains(row.id)
          ? await downloadedTextDirectory(row)
          : null;
      final text =
          (folder == null ? null : await readDownloadedChapter(folder)) ??
          await cache.getText(row);
      if (text == null) continue;
      found.add(i);
      pages.add(text);
    }
    final texts = await _textsOf(pages);
    return [
      for (final (at, i) in found.indexed)
        (section: i, text: texts[at], length: texts[at].length),
    ];
  }

  static Future<List<String>> _textsOf(List<String> pages) async =>
      pages.isEmpty
      ? const []
      : Isolate.run(() => [for (final page in pages) SectionText(page).text]);
}
