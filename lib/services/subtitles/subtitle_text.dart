import 'dart:io';

import 'package:archive/archive.dart';
import 'package:mangayomi/utils/chinese.dart';
import 'package:path/path.dart' as p;

typedef SubtitleBytes = ({String name, List<int> bytes});

typedef RarReader = Future<List<SubtitleBytes>> Function(String path);

final subtitleFileName = RegExp(r'\.(srt|ass|ssa|vtt)$', caseSensitive: false);

Future<List<SubtitleBytes>> subtitleFilesIn(
  List<int> bytes,
  String name, {
  RarReader? rar,
}) async {
  bool starts(List<int> magic) =>
      bytes.length >= magic.length &&
      Iterable<int>.generate(magic.length).every((i) => bytes[i] == magic[i]);
  if (starts(const [0x1F, 0x8B])) {
    return subtitleFilesIn(
      gzip.decode(bytes),
      name.replaceFirst(RegExp(r'\.gz$', caseSensitive: false), ''),
    );
  }
  if (starts(const [0x50, 0x4B, 0x03, 0x04])) {
    return [
      for (final file in ZipDecoder().decodeBytes(bytes).files)
        if (file.isFile && subtitleFileName.hasMatch(file.name))
          (name: file.name, bytes: file.content as List<int>),
    ];
  }
  if (starts(const [0x52, 0x61, 0x72, 0x21])) {
    if (rar == null) return const [];
    final folder = await Directory.systemTemp.createTemp('subtitle');
    try {
      final file = File(p.join(folder.path, 'subtitle.rar'));
      await file.writeAsBytes(bytes);
      return [
        for (final entry in await rar(file.path))
          if (subtitleFileName.hasMatch(entry.name))
            (name: entry.name.replaceAll(r'\', '/'), bytes: entry.bytes),
      ];
    } finally {
      await folder.delete(recursive: true);
    }
  }
  if (starts(const [0x37, 0x7A, 0xBC, 0xAF])) return const [];
  return [(name: name, bytes: bytes)];
}

final _kana = RegExp(r'[ぁ-ヺ]');
final _han = RegExp(r'[一-鿿]');

List<String> languagesOfText(String text) {
  var kana = 0, hangul = 0, han = 0, latin = 0, cyrillic = 0, arabic = 0;
  var persian = 0, thai = 0;
  for (final r in text.runes) {
    if (r >= 0x3041 && r <= 0x30FA) {
      kana++;
    } else if (r >= 0xAC00 && r <= 0xD7A3) {
      hangul++;
    } else if (r >= 0x4E00 && r <= 0x9FFF) {
      han++;
    } else if (r >= 0x41 && r <= 0x7A) {
      latin++;
    } else if (r >= 0x400 && r <= 0x4FF) {
      cyrillic++;
    } else if (r >= 0x620 && r <= 0x6FF) {
      arabic++;
      if ('پچژگ'.contains(String.fromCharCode(r))) persian++;
    } else if (r >= 0xE01 && r <= 0xE5B) {
      thai++;
    }
  }
  String chinese(String words) {
    final scripts = scriptsIn(words);
    return scripts.traditional > scripts.simplified ? 'zh-Hant' : 'zh-Hans';
  }

  if (kana > 50 && kana * 5 > han) {
    final rows = text.split('\n').where(_han.hasMatch);
    final plain = [...rows.where((row) => !_kana.hasMatch(row))];
    return [if (plain.length * 3 > rows.length) chinese(plain.join()), 'ja'];
  }
  if (hangul > 100) return const ['ko'];
  if (han > 100) return [chinese(text)];
  if (cyrillic > 200) return const ['ru'];
  if (arabic > 200) return [persian * 100 > arabic ? 'fa' : 'ar'];
  if (thai > 200) return const ['th'];
  if (latin > 500) {
    final words = RegExp(r"[a-z']+")
        .allMatches(text.toLowerCase())
        .map((m) => m[0]!)
        .toList();
    const english = {
      'the',
      'you',
      'and',
      'to',
      'of',
      'is',
      'it',
      'that',
      "i'm",
    };
    final hits = words.where(english.contains).length;
    if (hits * 12 > words.length) return const ['en'];
  }
  return const [];
}
