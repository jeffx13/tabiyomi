import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/book_reader/book_place.dart';
import 'package:mangayomi/modules/book_reader/book_texts.dart';
import 'package:mangayomi/modules/reader_common/novel_reader_controller_provider.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/services/web_chapter_html.dart'
    show rewriteImageSources;

class BookInfo {
  BookInfo(Map<String, dynamic> m)
    : toc = (m['toc'] as List? ?? const []).cast<Map>(),
      ticks = ticksIn(m),
      sectionIds = (m['sectionIds'] as List? ?? const []).cast<String>(),
      sectionHrefs = (m['sectionHrefs'] as List? ?? const []).cast<String>(),
      linear = (m['linear'] as List? ?? const []).cast<bool>(),
      starts = [
        for (final f in (m['starts'] as List? ?? const []).cast<num>())
          f.toDouble(),
      ],
      title = m['title'] as String? ?? '',
      language = m['language'] as String? ?? '',
      chinese = m['chinese'] == true,
      takesVertical = m['takesVertical'] == true,
      vertical = m['vertical'] == true,
      lastPage = m['lastPage'] as String?,
      rtl = m['dir'] == 'rtl',
      fixed = m['fixedLayout'] == true;

  final List<Map> toc;

  List<BookTick> ticks;
  final List<String> sectionIds;

  final List<String> sectionHrefs;

  final List<bool> linear;

  final List<double> starts;
  final String title;

  final String language;

  final bool chinese;

  final bool takesVertical;

  final bool vertical;
  final String? lastPage;
  final bool rtl;

  final bool fixed;
}

class OpenBook {
  OpenBook(this.reading, ProviderContainer providers)
    : opened = reading.chapter,
      webTexts = WebTexts(providers) {
    if (!opened.manga.isLoaded) opened.manga.loadSync();
  }

  final NovelReaderController reading;

  final Chapter opened;
  late final Manga manga = opened.manga.value!;

  late final lookKey = '${manga.id}';

  late final storyKey = web ? lookKey : '$lookKey-${rows.first.id}';

  late final bool web =
      (opened.archivePath ?? '').isEmpty && manga.isLocalArchive != true;

  final WebTexts webTexts;

  List<Chapter> rows = const [];

  String? epubPath;

  String? picturesAt;

  BookInfo? info;

  List<Chapter> rowOfSection = const [];

  void opens(BookInfo info) {
    final byUrl = {for (final r in rows) r.url: r};
    var current = rows.first;
    rowOfSection = [
      for (final (i, id) in info.sectionIds.indexed)
        current = web
            ? rows[i.clamp(0, rows.length - 1)]
            : byUrl[id] ?? current,
    ];
    this.info = info;
  }

  String get title =>
      info?.title.isNotEmpty == true ? info!.title : manga.name ?? '';

  int? get webChapters => web ? rows.length : null;

  String rowName(int index) =>
      index >= 0 && index < rows.length ? rows[index].name ?? '' : '';

  final refusals = <int, Object>{};

  Future<String?> sectionHtml(int index) async {
    final row = rows[index];
    final String text;
    try {
      text = await webTexts.of(row);
      refusals.remove(index);
    } catch (e) {
      refusals[index] = e;
      AppLogger.log('book reader: ${row.url}: $e', logLevel: LogLevel.warning);
      return null;
    }
    final pictures = picturesAt;
    final html = pictures == null
        ? text
        : await rewriteImageSources(text, (src) async {
            final scheme = Uri.tryParse(src)?.scheme;
            return scheme == 'http' || scheme == 'https'
                ? '$pictures${Uri.encodeQueryComponent(src)}'
                : null;
          });
    final title = const HtmlEscape().convert(row.name ?? '');
    return '<!DOCTYPE html><html><head><meta charset="utf-8"><title>$title</title></head><body>$html</body></html>';
  }
}
