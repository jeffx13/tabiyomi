import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/models/chapter_lock.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/src/rust/api/aidoku_wasm.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';

AidokuManga aidokuTitleOfLink(String link) => AidokuManga(
  sourceKey: '',
  key: _mangaKey(link),
  title: '',
  url: _mangaUrl(link),
  status: 0,
  contentRating: 1,
  viewer: 0,
  updateStrategy: 0,
);

AidokuChapter aidokuChapterOfLink(String link, {String? title}) =>
    AidokuChapter(
      key: _chapterKey(link),
      title: title,
      url: _chapterUrl(link),
      locked: false,
    );

MPages aidokuPagesOf(AidokuMangaPage res) {
  final list = res.entries.map((m) {
    return MManga(
      name: m.title,
      link: '${_esc(m.url ?? '')}|${_esc(m.key)}',
      imageUrl: m.cover,
      author: m.authors?.join(', '),
      artist: m.artists?.join(', '),
      description: m.description,
      genre: m.tags,
      status: _statusOf(m.status),
    );
  }).toList();

  return MPages(list: list, hasNextPage: res.hasNextPage);
}

MManga aidokuMangaOf(AidokuManga m, String fallbackUrl) {
  final mangaKey = m.key.isNotEmpty ? m.key : _mangaKey(fallbackUrl);
  final mangaUrl = m.url ?? _mangaUrl(fallbackUrl);

  final chapters = m.chapters?.map((c) {
    return MChapter(
      name: _chapterName(m.title, c),
      url:
          '${_esc(c.url ?? '')}|${_esc(c.key)}|${_esc(mangaKey)}|${_esc(mangaUrl ?? '')}',
      dateUpload: _millisecondsOf(c.dateUploaded)?.toString(),
      scanlator: c.scanlators?.join(', '),
      thumbnailUrl: c.thumbnail,
      locked: ChapterLock.of(c.locked),
    );
  }).toList();

  return MManga(
    name: m.title,
    link: '${_esc(mangaUrl ?? '')}|${_esc(mangaKey)}',
    imageUrl: m.cover,
    author: m.authors?.join(', '),
    artist: m.artists?.join(', '),
    description: m.description,
    genre: m.tags,
    status: _statusOf(m.status),
    chapters: chapters,
    nextUpdate: _millisecondsOf(m.nextUpdateTime),
  );
}

int? _millisecondsOf(int? seconds) => seconds == null ? null : seconds * 1000;

String _chapterName(String mangaTitle, AidokuChapter c) {
  final title = c.title?.trim() ?? '';
  final number = _figure(c.chapterNumber), volume = _figure(c.volumeNumber);
  if (title.isNotEmpty &&
      number ==
          _figure(_recognition.rawSeasonAndNumber(mangaTitle, title).$2) &&
      (number != null || volume == null)) {
    return title;
  }
  final where = [
    if (volume != null) 'Vol.$volume',
    if (number != null)
      volume == null && title.isEmpty ? 'Chapter $number' : 'Ch.$number',
  ].join(' ');
  return switch ((where, title)) {
    ('', '') => 'Chapter',
    ('', _) => title,
    (_, '') => where,
    _ => '$where - $title',
  };
}

final _recognition = ChapterRecognition();

/// The engine uses 32-bit floats: 12.1 arrives as 12.100000381469727
String? _figure(double? number) => number == null || number < 0
    ? null
    : ((number * 1000).round() / 1000).toString().replaceFirst(
        RegExp(r'\.0$'),
        '',
      );

Status _statusOf(int status) => switch (status) {
  1 => Status.ongoing,
  2 => Status.completed,
  3 => Status.canceled,
  4 => Status.onHiatus,
  _ => Status.unknown,
};

String _esc(String s) => s.replaceAll('%', '%25').replaceAll('|', '%7C');
String _unesc(String s) => s.replaceAll('%7C', '|').replaceAll('%25', '%');

List<String>? _linkParts(String url) =>
    url.contains('|') ? url.split('|').map(_unesc).toList() : null;

String _mangaKey(String url) {
  final parts = _linkParts(url);
  if (parts != null) {
    if (parts.length >= 3 && parts[2].isNotEmpty) return parts[2];
    if (parts.length >= 2 && parts[1].isNotEmpty) return parts[1];
  }
  final uri = Uri.tryParse(url);
  if (uri != null && uri.pathSegments.isNotEmpty) {
    final titleIdx = uri.pathSegments.indexOf('title');
    if (titleIdx != -1 && titleIdx + 1 < uri.pathSegments.length) {
      return uri.pathSegments[titleIdx + 1];
    }
    final mangaIdx = uri.pathSegments.indexOf('manga');
    if (mangaIdx != -1 && mangaIdx + 1 < uri.pathSegments.length) {
      return uri.pathSegments[mangaIdx + 1];
    }
    return uri.pathSegments.first;
  }
  return url;
}

String? _mangaUrl(String url) {
  final parts = _linkParts(url);
  if (parts != null) {
    final u = parts.length >= 4 ? parts[3] : parts[0];
    return u.isEmpty ? null : u;
  }
  final uri = Uri.tryParse(url);
  if (uri != null && uri.pathSegments.isNotEmpty) {
    return '${uri.scheme}://${uri.host}/${uri.pathSegments.first}';
  }
  return url;
}

String _chapterKey(String url) {
  final parts = _linkParts(url);
  if (parts != null && parts.length >= 2 && parts[1].isNotEmpty) {
    return parts[1];
  }
  final uri = Uri.tryParse(url);
  if (uri != null && uri.pathSegments.isNotEmpty) {
    final chapterIdx = uri.pathSegments.indexOf('chapter');
    if (chapterIdx != -1 && chapterIdx + 1 < uri.pathSegments.length) {
      return uri.pathSegments[chapterIdx + 1];
    }
    final segments = uri.pathSegments
        .where((s) => s.isNotEmpty && s != 'index.html')
        .toList();
    if (segments.isNotEmpty) {
      if (segments.length > 1 && int.tryParse(segments.last) != null) {
        return segments[segments.length - 2];
      }
      return segments.last;
    }
  }
  return url;
}

String? _chapterUrl(String url) {
  final parts = _linkParts(url);
  if (parts == null) return url;
  return parts[0].isEmpty ? null : parts[0];
}
