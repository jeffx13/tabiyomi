import 'dart:async';
import 'dart:typed_data';

import 'package:mangayomi/modules/lookup/dictionary.dart';
import 'package:mangayomi/modules/lookup/lookup_http.dart';
import 'package:mangayomi/modules/lookup/lookup_sources.dart';
import 'package:mangayomi/modules/read_aloud/novel_tts_service.dart';
import 'package:material_ui/material_ui.dart';

Future<void> sayWord(
  String word,
  String language, {
  required bool us,
  required List<Future<WordEntry?>> entries,
  required bool Function() wanted,
}) async {
  final url = await _recording(entries, us: us);
  if (!wanted()) return;
  final recording = url;
  // wait() also holds back read aloud restarted from the headphones
  final voice = NovelTtsService.instance..wait();
  await voice.speakWord(
    word,
    language,
    recording: recording == null
        ? null
        : () async => await lookupChannel<bool>('play', recording) == true,
  );
}

Future<String?> _recording(
  List<Future<WordEntry?>> entries, {
  required bool us,
}) async {
  final waited = Stopwatch()..start();
  for (final entry in entries) {
    final left = const Duration(seconds: 3) - waited.elapsed;
    final found = await entry.timeout(
      left.isNegative ? Duration.zero : left,
      onTimeout: () => null,
    );
    if (found?.audio(us: us) case final url?) return url;
  }
  return null;
}

typedef WordSound = ({Uint8List bytes, String ext});

Future<WordSound?> wordSound(
  String word,
  String language, {
  required bool us,
  required List<Future<WordEntry?>> entries,
}) async {
  try {
    if (await _recording(entries, us: us) case final url?) {
      final uri = Uri.parse(url);
      final response = await lookupClient
          .get(uri, headers: {'User-Agent': lookupUserAgent})
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
        final ext = uri.path.split('.').last.toLowerCase();
        return (
          bytes: response.bodyBytes,
          ext: const {'ogg', 'wav'}.contains(ext) ? ext : 'mp3',
        );
      }
    }
  } catch (_) {}
  try {
    return await NovelTtsService.instance.wordFile(word, language);
  } catch (_) {
    return null;
  }
}

class CardVoice extends ValueNotifier<String?> {
  CardVoice() : super(null);

  bool _gone = false;

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }

  Future<void> say(String text, String language) async {
    final voice = NovelTtsService.instance;
    if (value == text) return voice.endWord();
    voice.wait();
    value = text;
    try {
      await voice.speakWord(text, language);
    } finally {
      if (!_gone && value == text) value = null;
    }
  }

  void hush() {
    if (value != null) unawaited(NovelTtsService.instance.endWord());
  }
}
