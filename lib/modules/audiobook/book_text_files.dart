import 'dart:io';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/modules/audiobook/subtitle_sentences.dart';
import 'package:mangayomi/services/book_voice/book_voice.dart';
import 'package:mangayomi/services/book_voice/listening.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/subtitles/subtitle_file.dart';
import 'package:mangayomi/services/subtitles/subtitle_lines.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/text_decoder.dart';
import 'package:path/path.dart' as p;

const textExtensions = ['srt', 'vtt', 'lrc', 'ass', 'ssa'];

bool isTextFile(String path) => textExtensions.contains(
  p.extension(path).toLowerCase().replaceFirst('.', ''),
);

Future<BookText?> readBookText(String path, {String? name}) =>
    _textIn(name ?? p.basename(path), File(path).readAsBytes);

Future<BookText?> _textIn(
  String source,
  Future<List<int>> Function() read,
) async {
  try {
    final sentences = sentencesOf(parseSubtitleLines(decodeText(await read())));
    return sentences.isEmpty ? null : (source: source, sentences: sentences);
  } catch (error, stack) {
    recordError(error, stack: stack, source: 'book_text');
    return null;
  }
}

Future<String?> textBeside(String soundPath) async {
  final base = p.withoutExtension(soundPath);
  for (final extension in textExtensions) {
    for (final ending in [extension, extension.toUpperCase()]) {
      final path = '$base.$ending';
      if (await File(path).exists()) return path;
    }
  }
  return null;
}

Future<BookText?> bookTextOf(Chapter file, Video sound, Track? given) async {
  final (:text, :removed) = BookVoice.instance.text(file);
  if (text != null || BookVoice.instance.hasBook(file.mangaId!)) return text;
  if (given case Track(file: final named?, :final label)) {
    final text = await _textIn(
      label ?? '',
      () => fetchSubtitle(
        named,
        MClient.httpClient(settings: MClient.downloadSettings),
        video: sound.originalUrl,
        headers: sound.headers,
      ),
    );
    if (text != null) return text;
  }
  if (removed || !p.isAbsolute(sound.originalUrl)) return null;
  final beside = await textBeside(sound.originalUrl);
  return beside == null ? null : readBookText(beside);
}

typedef Picked = ({String path, String name});

Future<({bool bad, List<String> over})> keepBookTexts(
  List<Picked> picked, {
  required List<Chapter> files,
  required Chapter playing,
}) async {
  String base(String path) => p.basenameWithoutExtension(path).toLowerCase();
  final ordered = [...picked]
    ..sort((a, b) => base(a.name).compareTo(base(b.name)));
  final named = {
    for (final one in ordered)
      one: files
          .where((f) => base(f.archivePath ?? f.name ?? '') == base(one.name))
          .firstOrNull,
  };
  final taken = {for (final file in named.values) ?file?.id};
  final from = files.indexWhere((f) => f.id == playing.id);
  final free = [
    for (final f in files.skip(
      ordered.length == files.length || from < 0 ? 0 : from,
    ))
      if (!taken.contains(f.id)) f,
  ].iterator;
  var bad = false, replaced = false;
  final over = <String>[];
  for (final one in ordered) {
    final text = isTextFile(one.name)
        ? await readBookText(one.path, name: one.name)
        : null;
    if (text == null) {
      bad = true;
      continue;
    }
    final file = named[one] ?? (free.moveNext() ? free.current : null);
    if (file == null) {
      over.add(one.name);
      continue;
    }
    if (!replaced) {
      BookListening.instance.cancel();
      BookVoice.instance.keepBook(playing.mangaId!, null);
      replaced = true;
    }
    BookVoice.instance.keepText(file, text);
  }
  return (bad: bad, over: over);
}
