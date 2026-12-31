import 'dart:async';
import 'dart:io';

import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/src/rust/api/epub.dart';
import 'package:html/parser.dart';
import 'package:mangayomi/services/source_workers.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/services/epub_images.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/services/web_chapter_files.dart';
import 'package:mangayomi/services/web_chapter_html.dart';
import 'package:mangayomi/services/local_books/book_chapters.dart';
import 'package:mangayomi/services/local_books/epub_structure.dart';
import 'package:mangayomi/services/local_books/local_file_classifier.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/services/local_books/txt_book.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/log/logger.dart';
part 'get_html_content.g.dart';

({int id, String text})? textAtHand;

@riverpod
Future<(String, EpubNovel?)> getHtmlContent(
  Ref ref, {
  required Chapter chapter,
}) async {
  final keepAlive = ref.keepAlive();
  try {
    if (!chapter.manga.isLoaded) {
      chapter.manga.loadSync();
    }
    final manga = chapter.manga.value!;
    if ((manga.isLocalArchive ?? false) ||
        (chapter.archivePath ?? '').isNotEmpty) {
      return await _localBook(chapter);
    }
    if (textAtHand case (:final id, :final text) when id == chapter.id) {
      textAtHand = null;
      return (text, null);
    }
    final directory = await downloadedTextDirectory(chapter);
    final downloaded = directory == null
        ? null
        : await readDownloadedChapter(directory);
    if (downloaded != null) {
      return (_buildHtml(downloaded, web: true, pictures: directory), null);
    }
    await chapter.forgetLostDownload();

    final cache = ChapterCache();
    final kept = await cache.getText(chapter);
    final source = sourceOf(manga);
    if (source == null) {
      if (kept != null) return (kept, null);
      throw localizedMessage((l) => l.source_not_installed);
    }
    final proxyServer = ref.read(androidProxyServerStateProvider);
    Future<String> fetch() async {
      final html = await explainingSourceFailures(
        () => sourceWorkers.getHtmlContent(
          source: source,
          name: manga.name!,
          url: chapter.url!,
          proxyServer: proxyServer,
        ),
        nothing: (html) => html.trim().isEmpty,
      );
      final withPictures = await resolveImageSources(
        html,
        chapterPageUrl(source.baseUrl, chapter.url),
      );
      return _buildHtml(withPictures, web: true);
    }

    if (kept == null) return (await fetch(), null);
    if (settingsRepository.current.incognitoMode != true) {
      unawaited(
        fetch().then(
          (text) => cache.keepText(chapter, text, fresh: true),
          onError: (Object e) =>
              AppLogger.log('getHtmlContent: ${chapter.url}: $e'),
        ),
      );
    }
    return (kept, null);
  } finally {
    keepAlive.close();
  }
}

Future<(String, EpubNovel?)> _localBook(Chapter chapter) async {
  final file = await bringLocalFile(chapter);
  if (!hasSections(file)) {
    throw localizedMessage((l10n) => l10n.book_format_not_supported);
  }
  try {
    final archivePath = await asEpub(file);
    EpubNovel book;
    String htmlContent = "";
    if (chapter.url != null && chapter.url!.isNotEmpty) {
      final structure = await readEpubStructureInIsolate(archivePath);
      final sections = chapterSections(
        [for (final s in structure.spine) s.id],
        chapter.url!,
        {
          for (final c in chapter.manga.value!.chapters)
            if (c.archivePath == chapter.archivePath) c.url ?? '',
        },
      );
      htmlContent = [
        for (final section in sections)
          await getChapterContent(epubPath: archivePath, chapterPath: section),
      ].join('\n');
      final meta = await parseEpubFromPath(
        epubPath: archivePath,
        fullData: false,
      );
      book = EpubNovel(
        name: meta.name,
        cover: meta.cover,
        summary: meta.summary,
        author: meta.author,
        artist: meta.artist,
        chapters: const [],
        images: epubImagesUsedBy(archivePath, htmlContent),
        stylesheets: const [],
      );
    } else {
      book = await parseEpubFromPath(epubPath: archivePath, fullData: true);
      for (var subChapter in book.chapters) {
        htmlContent += "\n<hr/>\n${subChapter.content}";
      }
    }
    return (_buildHtml(htmlContent), book);
  } catch (e, st) {
    AppLogger.log(
      'getHtmlContent: epub parse failed: $e\n$st',
      logLevel: LogLevel.error,
    );
    throw localizedMessage((l10n) => l10n.book_cannot_open('$e'));
  }
}

/// Only a download's pictures may point at local files
String _buildHtml(String input, {bool web = false, Directory? pictures}) {
  final document = parse(input);

  stripUnsafeMarkup(document);
  if (web && !hasReadableContent(document)) {
    throw localizedMessage((l) => l.chapter_has_no_text);
  }

  for (final image in document.querySelectorAll('img[src]')) {
    final src = image.attributes['src']!.trim();
    final file = pictures == null ? null : keptPicture(src, pictures);
    if (file != null) {
      image.attributes['src'] = '${file.absolute.uri}';
    } else if (src.toLowerCase().startsWith('file:')) {
      image.attributes.remove('src');
    }
  }

  document.querySelectorAll('table').forEach((table) {
    table.attributes['style'] =
        '${table.attributes['style'] ?? ''} border-collapse: collapse; width: 100%; margin: 10px 0;';
  });

  document.querySelectorAll('td, th').forEach((cell) {
    cell.attributes['style'] =
        '${cell.attributes['style'] ?? ''} border: 1px solid #ddd; padding: 8px;';
  });

  document.querySelectorAll('blockquote').forEach((quote) {
    quote.attributes['style'] =
        '${quote.attributes['style'] ?? ''} border-left: 4px solid #ccc; padding-left: 15px; margin: 10px 0; font-style: italic;';
  });

  // Don't decode entities: "&lt;Level Up&gt;" would become a tag
  final htmlContent = document.body?.innerHtml ?? input;
  return '''<div id="readerViewContent">$htmlContent</div>''';
}
