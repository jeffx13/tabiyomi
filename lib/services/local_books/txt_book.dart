library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart' show Archive, ArchiveFile, ZipEncoder;
import 'package:crypto/crypto.dart' show md5;
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/local_books/local_file_classifier.dart';
import 'package:mangayomi/utils/text_decoder.dart';
import 'package:path/path.dart' as p;

class TxtSection {
  TxtSection(this.title, {this.depth = 0});
  final String? title;
  int depth;
  final paragraphs = <String>[];
}

class TxtBook {
  const TxtBook({
    required this.title,
    required this.author,
    required this.language,
    required this.sections,
    required this.chaptered,
  });

  final String title;
  final String author;
  final String language;
  final List<TxtSection> sections;

  final bool chaptered;
}

const _numeral = r'0-9０-９零〇一二两兩三四五六七八九十百千万萬壹贰貳叁叄參肆伍陆陸柒捌玖拾';

/// Units that also start common words need a space or mark after
final _numbered = RegExp(
  '^(?:正文[ \u3000]*)?第[ \u3000]*[$_numeral]+[ \u3000]*'
  r'(?:(?<chapter>[章回节節话話])(?![合次来來])|(?<volume>[卷部])(?=$|[\s　:：、.·\-—《【（(])'
  r'|[集篇折幕](?=$|[\s　:：、.·\-—《【（(]))',
);
final _volume = RegExp('^卷[ \u3000]*[$_numeral]+(?=\$|[\\s　:：、.·\\-—])');
final _named = RegExp(
  r'^(?:序章|序幕|序言|楔子|引子|前言|尾声|尾聲|终章|終章|后记|後記|外传|外傳|'
  r'プロローグ|エピローグ|幕間|あとがき|まえがき|프롤로그|에필로그)'
  r'(?=$|[\s　:：、.·\-—（(【《])|^番外(?:篇|編)?',
);
final _korean = RegExp(r'^제\s*[0-9]+\s*[장화회편]');
const _words =
    'one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|'
    'thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|'
    'thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred';
final _english = RegExp(
  '^(?:(chapter)|(book|part|volume))\\s+'
  '(?:[0-9]+|[ivxlcdm]+|(?:$_words)(?:[ -](?:$_words))*)'
  r'(?=$|[\s.:\-—])',
  caseSensitive: false,
);
final _englishNamed = RegExp(
  r'^(?:prologue|epilogue|introduction|foreword|preface|afterword|interlude)'
  r'(?=$|\s*[.:\-—])',
  caseSensitive: false,
);

enum _Heading { volume, chapter }

_Heading? _headingOf(String line) {
  if (line.length > 50 || RegExp(r'[。，,；;]$').hasMatch(line)) return null;
  if (_numbered.firstMatch(line) case final m?) {
    return m.namedGroup('volume') != null ? _Heading.volume : _Heading.chapter;
  }
  if (_volume.hasMatch(line)) return _Heading.volume;
  if (_english.firstMatch(line) case final m?) {
    return m[2] != null ? _Heading.volume : _Heading.chapter;
  }
  if (_named.hasMatch(line) ||
      _englishNamed.hasMatch(line) ||
      _korean.hasMatch(line)) {
    return _Heading.chapter;
  }
  return null;
}

String _trim(String line) => line.replaceAll(
  RegExp('^[\\s\u3000\u00a0\ufeff]+|[\\s\u3000\u00a0]+\$'),
  '',
);

List<String> _lines(String text) {
  final lines = [
    for (final line in const LineSplitter().convert(text)) _trim(line),
  ];
  if (!_hardWrapped(lines)) return lines;
  final joined = <String>[];
  var open = false;
  for (final line in lines) {
    if (line.isEmpty || _headingOf(line) != null) {
      joined.add(line);
      open = false;
    } else if (open) {
      joined.last = '${joined.last} $line';
    } else {
      joined.add(line);
      open = true;
    }
  }
  return joined;
}

bool _hardWrapped(List<String> lines) {
  var filled = 0, wide = 0, cjk = 0, blank = 0;
  for (final line in lines.take(2000)) {
    if (line.isEmpty) {
      blank++;
      continue;
    }
    filled++;
    if (line.length >= 45 && line.length <= 90) wide++;
    if (line.codeUnitAt(0) >= 0x2E80) cjk++;
  }
  return filled > 20 &&
      blank * 12 > filled &&
      cjk * 4 < filled &&
      wide * 2 > filled;
}

const _sectionLength = 40000;

List<TxtSection> _sections(List<String> lines, String bookTitle) {
  final found = <(TxtSection, _Heading?)>[(TxtSection(bookTitle), null)];
  for (final line in lines) {
    if (line.isEmpty) continue;
    if (_headingOf(line) case final heading?) {
      found.add((TxtSection(line), heading));
    } else {
      found.last.$1.paragraphs.add(line);
    }
  }
  for (var i = 1; i < found.length;) {
    var end = i;
    while (end < found.length &&
        found[end].$1.paragraphs.isEmpty &&
        found[end].$2 == _Heading.chapter) {
      end++;
    }
    if (end - i >= 3) {
      found[i - 1].$1.paragraphs.addAll([
        for (final (section, _) in found.getRange(i, end)) section.title!,
      ]);
      found.removeRange(i, end);
    } else {
      i = end + 1;
    }
  }
  final volumes = found.any((f) => f.$2 == _Heading.volume);
  final sections = <TxtSection>[];
  for (final (section, heading) in found) {
    if (heading == null && section.paragraphs.isEmpty && found.length > 1) {
      continue;
    }
    section.depth = volumes && heading == _Heading.chapter ? 1 : 0;
    final all = [...section.paragraphs];
    section.paragraphs.clear();
    sections.add(section);
    var part = section;
    var size = 0;
    for (final paragraph in all) {
      if (size > _sectionLength) {
        sections.add(part = TxtSection(null));
        size = 0;
      }
      part.paragraphs.add(paragraph);
      size += paragraph.length;
    }
  }
  return sections;
}

final _labelledAuthor = RegExp(r'作者\s*[：:\s]\s*(.+)$');
final _bracketed = RegExp(r'[\[(（【［]\s*([^\])）】］]+?)\s*[\])）】］]');

String? _person(String? name) {
  final clean = name?.trim().replaceAll(
    RegExp(r'^[\p{P}\p{S}\s]+|[\p{P}\p{S}\s]+$', unicode: true),
    '',
  );
  if (clean == null ||
      clean.isEmpty ||
      clean.length > 30 ||
      RegExp(r'[:：]|\d{4}').hasMatch(clean)) {
    return null;
  }
  return clean;
}

(String, String) txtDetails(String fileName, List<String> head) {
  var title = '';
  String? author, guess;
  final named = RegExp(r'《([^》]+)》(.*)').firstMatch(fileName);
  if (named != null) {
    title = named[1]!.trim();
    final rest = named[2]!.trim();
    author = _person(_labelledAuthor.firstMatch(rest)?[1]);
    guess = _person(_bracketed.firstMatch(rest)?[1] ?? rest);
  } else if (_labelledAuthor.firstMatch(fileName) case final m?) {
    author = _person(m[1]);
    title = fileName.substring(0, m.start).trim();
  }
  String? inText;
  for (final line in head) {
    final labelled = RegExp(
      r'^(?:作者|Author)\s*[：:]\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(line);
    inText ??= _person(labelled?[1]);
    if (title.isEmpty) {
      title =
          RegExp(
            r'^(?:书名|書名|Title)\s*[：:]\s*(.+)$|^《([^》]+)》$',
            caseSensitive: false,
          ).firstMatch(line)?.groups([1, 2]).nonNulls.firstOrNull?.trim() ??
          '';
    }
  }
  return (title.isEmpty ? fileName : title, author ?? inText ?? guess ?? '');
}

String _language(List<String> lines) {
  var han = 0, kana = 0, hangul = 0, all = 0;
  for (final line in lines.take(200)) {
    for (final c in line.codeUnits) {
      all++;
      if (c >= 0x4E00 && c <= 0x9FFF) han++;
      if (c >= 0x3041 && c <= 0x30FF) kana++;
      if (c >= 0xAC00 && c <= 0xD7A3) hangul++;
    }
  }
  if (kana * 20 > all) return 'ja';
  if (hangul * 5 > all) return 'ko';
  return han * 5 > all ? 'zh' : 'en';
}

TxtBook parseTxt(Uint8List bytes, String fileName) {
  final lines = _lines(decodeText(bytes));
  final head = lines.where((l) => l.isNotEmpty).take(30).toList();
  final (title, author) = txtDetails(fileName, head);
  final sections = _sections(lines, title);
  return TxtBook(
    title: title,
    author: author,
    language: _language(lines),
    sections: sections,
    chaptered: sections.where((s) => s.title != null).length > 1,
  );
}

TxtBook readTxt(String path) =>
    parseTxt(File(path).readAsBytesSync(), p.basenameWithoutExtension(path));

String txtSectionId(int i) => 's$i';

String txtSectionPath(int i) => 'text/s$i.xhtml';

bool isTxtPath(String? path) => (path ?? '').toLowerCase().endsWith('.txt');

int? txtSectionNumber(String? id) =>
    int.tryParse(RegExp(r'^s(\d+)$').firstMatch(id ?? '')?[1] ?? '');

String? shiftTxtCfi(String? cfi, int by) => cfi?.replaceFirstMapped(
  RegExp(r'^epubcfi\(/6/(\d+)(\[[^\]]*\])?!'),
  (m) => 'epubcfi(/6/${int.parse(m[1]!) + 2 * by}!',
);

String? shiftTxtPlaces(String? json, int by) {
  if (json == null || by == 0) return json;
  Object? moved(Object? value, [String? field]) => switch (value) {
    Map<String, dynamic>() => {
      for (final MapEntry(:key, :value) in value.entries)
        key: moved(value, key),
    },
    List() => [for (final each in value) moved(each)],
    String() when field == 'cfi' => shiftTxtCfi(value, by),
    String() when field == 'section' || field == 'sectionId' =>
      switch (txtSectionNumber(value)) {
        final n? when n + by >= 0 => txtSectionId(n + by),
        _ => value,
      },
    _ => value,
  };
  try {
    return jsonEncode(moved(jsonDecode(json)));
  } on FormatException {
    return json;
  }
}

String _escape(String s) => s
    .replaceAll(RegExp('[\u0000-\u0008\u000b\u000c\u000e-\u001f]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _xhtml(String language, String title, String body) =>
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<html xmlns="http://www.w3.org/1999/xhtml" '
    'xmlns:epub="http://www.idpf.org/2007/ops" lang="$language">'
    '<head><title>${_escape(title)}</title></head><body>$body</body></html>';

Uint8List txtToEpub(TxtBook book) {
  final archive = Archive();
  void add(String name, String text) {
    final bytes = utf8.encode(text);
    archive.add(ArchiveFile.noCompress(name, bytes.length, bytes));
  }

  add('mimetype', 'application/epub+zip');
  add(
    'META-INF/container.xml',
    '<?xml version="1.0"?><container version="1.0" '
        'xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>'
        '<rootfile full-path="book.opf" '
        'media-type="application/oebps-package+xml"/></rootfiles></container>',
  );
  final ids = [for (var i = 0; i < book.sections.length; i++) i];
  add(
    'book.opf',
    '<?xml version="1.0" encoding="utf-8"?><package '
        'xmlns="http://www.idpf.org/2007/opf" version="3.0" '
        'unique-identifier="id"><metadata '
        'xmlns:dc="http://purl.org/dc/elements/1.1/">'
        '<dc:identifier id="id">txt</dc:identifier>'
        '<dc:title>${_escape(book.title)}</dc:title>'
        '<dc:creator>${_escape(book.author)}</dc:creator>'
        '<dc:language>${book.language}</dc:language></metadata><manifest>'
        '<item id="nav" href="nav.xhtml" properties="nav" '
        'media-type="application/xhtml+xml"/>'
        '${[for (final i in ids) '<item id="${txtSectionId(i)}" href="${txtSectionPath(i)}" media-type="application/xhtml+xml"/>'].join()}'
        '</manifest><spine>'
        '${[for (final i in ids) '<itemref idref="${txtSectionId(i)}"/>'].join()}'
        '</spine></package>',
  );
  final toc = StringBuffer('<nav epub:type="toc"><ol>');
  var nested = false, open = false;
  for (final (i, section) in book.sections.indexed) {
    final title = section.title;
    if (title == null || !book.chaptered) continue;
    final deeper = section.depth > 0 && open;
    if (deeper && !nested) {
      toc.write('<ol>');
      nested = true;
    } else {
      if (open) toc.write('</li>');
      if (!deeper && nested) {
        toc.write('</ol></li>');
        nested = false;
      }
    }
    toc.write('<li><a href="${txtSectionPath(i)}">${_escape(title)}</a>');
    open = true;
  }
  if (open) toc.write('</li>');
  if (nested) toc.write('</ol></li>');
  toc.write('</ol></nav>');
  add('nav.xhtml', _xhtml(book.language, book.title, '$toc'));
  for (final (i, section) in book.sections.indexed) {
    final title = section.title;
    final body = StringBuffer();
    if (title != null && book.chaptered) {
      body.write('<h2>${_escape(title)}</h2>');
    }
    for (final paragraph in section.paragraphs) {
      body.write('<p>${_escape(paragraph)}</p>');
    }
    add(txtSectionPath(i), _xhtml(book.language, title ?? book.title, '$body'));
  }
  return ZipEncoder().encodeBytes(archive);
}

Future<String> asEpub(String path) async {
  if (!isTxtFile(path)) return path;
  final stat = await File(path).stat();
  final key = md5.convert(
    utf8.encode('$path:${stat.size}:${stat.modified.millisecondsSinceEpoch}'),
  );
  final cache = await StorageProvider().createCacheDirectory(txtBooksFolder);
  final made = File(
    p.join(cache.path, '$key', '${p.basenameWithoutExtension(path)}.epub'),
  );
  if (!await made.exists()) {
    await (_making[made.path] ??= _make(path, made.path).whenComplete(() {
      // Block body, or it awaits the future it removes, itself
      _making.remove(made.path);
    }));
    await _keepLatest(cache, made.parent.path);
  } else {
    try {
      await made.setLastModified(DateTime.now());
    } on FileSystemException {
      // Only used to delete the oldest copies
    }
  }
  return made.path;
}

const txtBooksFolder = 'txt_books';
const _keptTxtBooks = 5;

Future<void> _keepLatest(Directory cache, String justMade) async {
  final opened = <(DateTime, Directory)>[];
  await for (final folder in cache.list()) {
    if (folder is! Directory || p.equals(folder.path, justMade)) continue;
    if (_making.keys.any((path) => p.isWithin(folder.path, path))) continue;
    var at = DateTime(0);
    await for (final book in folder.list()) {
      at = (await book.stat()).modified;
    }
    opened.add((at, folder));
  }
  opened.sort((a, b) => b.$1.compareTo(a.$1));
  for (final (_, folder) in opened.skip(_keptTxtBooks - 1)) {
    try {
      await folder.delete(recursive: true);
    } on FileSystemException {
      // Windows can't delete an open file
    }
  }
}

final _making = <String, Future<void>>{};

/// Top level, so the isolate only captures the paths
Future<void> _make(String from, String to) => Isolate.run(() {
  final part = File('$to.part')..parent.createSync(recursive: true);
  part.writeAsBytesSync(txtToEpub(readTxt(from)));
  part.renameSync(to);
});
