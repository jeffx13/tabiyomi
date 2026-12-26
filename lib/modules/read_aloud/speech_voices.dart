import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/modules/read_aloud/azure_speech_settings.dart';
import 'package:mangayomi/modules/read_aloud/speech_engine.dart';
import 'package:mangayomi/modules/read_aloud/system_speech_engine.dart';
import 'package:mangayomi/modules/read_aloud/voices.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class SpeechVoices {
  SpeechVoices({SpeechEngine? engine, required this._cloud}) : _given = engine;

  final system = SystemSpeechEngine();
  final SpeechEngine? _given;

  SpeechEngine get local => _given ?? system;

  final Future<SpeechEngine?> Function() _cloud;

  bool cloudFailed = false;

  String? _language;
  Map<String, Map<String, String>> _kept = const {};
  Map<String, Map<String, String>> _dialogue = const {};

  List<Voice>? _installed;

  bool setLanguage(String? language) {
    if (language == _language) return false;
    _language = language;
    return true;
  }

  bool setVoices(
    Map<String, Map<String, String>> voices, [
    Map<String, Map<String, String>> dialogue = const {},
  ]) {
    if (mapEquals(_kept.map(_flat), voices.map(_flat)) &&
        mapEquals(_dialogue.map(_flat), dialogue.map(_flat))) {
      return false;
    }
    _kept = voices;
    _dialogue = dialogue;
    cloudFailed = false;
    return true;
  }

  static MapEntry<String, String> _flat(String key, Map<String, String> v) =>
      MapEntry(key, '${v['locale']} ${v['name']} ${v['identifier']}');

  Future<List<Voice>> installed() async {
    if (!readAloudAvailable) return const [];
    try {
      final voices = await system.voices();
      return _installed = isApple ? [...voices.where(isNaturalVoice)] : voices;
    } catch (e) {
      AppLogger.log('[read aloud] no voices: $e');
      return const [];
    }
  }

  Future<void> load() async {
    if (_installed == null) await installed();
  }

  static String _localeOf(String? language) => speechLocale(
    language ?? PlatformDispatcher.instance.locale.toLanguageTag(),
  );

  String systemVoice([String language = '']) {
    final locale = _localeOf(language.isEmpty ? _language : language);
    final kept = _kept[voiceKey(locale)];
    final installed = _installed;
    final voice =
        kept != null &&
            !isCloudVoice(kept) &&
            (installed == null || installed.any((v) => sameVoice(v, kept)))
        ? kept
        : bestVoice(installed ?? const [], locale);
    return jsonEncode({'locale': locale, ...?voice});
  }

  Future<(SpeechEngine, String)?> dialogue() async {
    final locale = _localeOf(_language);
    final voice = _dialogue[voiceKey(locale)];
    if (voice == null) return null;
    if (isCloudVoice(voice)) {
      if (cloudFailed) return null;
      final engine = await _cloud();
      return engine == null ? null : (engine, voice['name']!);
    }
    if (_installed case final installed?
        when !installed.any((v) => sameVoice(v, voice))) {
      return null;
    }
    return (local, jsonEncode({'locale': locale, ...voice}));
  }

  static String systemId(Voice voice) =>
      jsonEncode({'locale': speechLocale(voice['locale'] ?? ''), ...voice});

  Future<SpeechEngine?> cloud() => _cloud();

  Future<(SpeechEngine, String)> chosen() async {
    final key = voiceKey(_localeOf(_language));
    final voice = _kept[key] ?? azureVoiceFor(key);
    if (voice != null && isCloudVoice(voice) && !cloudFailed) {
      if (await _cloud() case final engine?) return (engine, voice['name']!);
    }
    return (local, systemVoice());
  }
}
