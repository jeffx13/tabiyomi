import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart';
import 'package:mangayomi/modules/read_aloud/azure_speech.dart';
import 'package:mangayomi/modules/read_aloud/azure_speech_engine.dart';
import 'package:mangayomi/modules/read_aloud/speech_engine.dart';
import 'package:mangayomi/modules/read_aloud/voices.dart';
import 'package:mangayomi/services/secure_storage.dart';
import 'package:mangayomi/utils/app_mpv.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Keep the key in secure storage, backups carry the options
class AzureSpeechSettings {
  const AzureSpeechSettings({this.key = '', this.region = ''});

  static const _keyName = 'tts_azure_key';
  static const _regionName = 'tts_azure_region';

  final String key;
  final String region;

  bool get isSet => key.isNotEmpty && region.isNotEmpty;

  static AzureSpeechSettings? _now;

  static Future<AzureSpeechSettings> load() async {
    if (_now case final now?) return now;
    try {
      final key = await deviceOnlySecureStorage.read(key: _keyName);
      final region = await deviceOnlySecureStorage.read(key: _regionName);
      return _now = AzureSpeechSettings(
        key: key?.trim() ?? '',
        region: region?.trim().toLowerCase() ?? '',
      );
    } catch (_) {
      return const AzureSpeechSettings();
    }
  }

  static Future<bool> save(AzureSpeechSettings s) async {
    await clear();
    final now = _now = AzureSpeechSettings(
      key: s.key.trim(),
      region: s.region.trim().toLowerCase(),
    );
    try {
      for (final (name, value) in [
        (_keyName, now.key),
        (_regionName, now.region),
      ]) {
        if (value.isNotEmpty) {
          await deviceOnlySecureStorage.write(key: name, value: value);
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> clear() async {
    _now = const AzureSpeechSettings();
    try {
      await deviceOnlySecureStorage.delete(key: _keyName);
      await deviceOnlySecureStorage.delete(key: _regionName);
    } catch (_) {}
  }

  AzureSpeechClient client(AzureUsage? usage) =>
      AzureSpeechClient(key: key, region: region, usage: usage);
}

AzureUsage? _usage;

Future<AzureUsage> azureUsage() async {
  if (_usage != null) return _usage!;
  final dir = await getApplicationSupportDirectory();
  return _usage = AzureUsage(File(p.join(dir.path, 'azure_speech_usage.json')));
}

class MediaKitAzurePlayer implements AzureAudioPlayer {
  MediaKitAzurePlayer()
    : _player = Player(
        platformPlayer: AppMpv(
          configuration: const PlayerConfiguration(
            options: {
              'audio-pitch-correction': 'yes',
              // Gapless ends a file 0.25 s early
              'gapless-audio': 'no',
            },
          ),
        ),
      ) {
    _player.stream.completed.listen((done) {
      if (done && _opened) _end(true);
    });
    _player.stream.error.listen((e) {
      if (_done != null && !_done!.isCompleted) {
        _done!.completeError(_cannotPlay(e));
      }
    });
    _player.stream.position.listen((d) {
      if (_opened) _position.add(d);
    });
  }

  SpeechEngineError _cannotPlay(Object e) => SpeechEngineError(
    localizedMessage((l10n) => l10n.tts_fail_play_audio('$e')),
  );

  final Player _player;
  final _position = StreamController<Duration>.broadcast();
  Completer<bool>? _done;
  bool _opened = false;

  @override
  Stream<Duration> get position => _position.stream;

  void _end(bool completed) {
    _opened = false;
    if (_done != null && !_done!.isCompleted) _done!.complete(completed);
  }

  @override
  Future<bool> play(
    String path, {
    required double rate,
    Duration from = Duration.zero,
    bool paused = false,
  }) async {
    _end(false);
    final done = _done = Completer<bool>();
    try {
      await _player.setRate(rate);
      await _player.open(Media(path, start: from), play: !paused);
    } catch (e) {
      throw _cannotPlay(e);
    }
    if (!done.isCompleted) _opened = true;
    return done.future;
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> resume() => _player.play();

  @override
  Future<void> stop() async {
    _end(false);
    await _player.stop();
  }

  @override
  Future<void> dispose() async {
    _end(false);
    await _position.close();
    await _player.dispose();
  }
}

AzureSpeechClient? _client;

Future<AzureSpeechClient?> azureSpeechClient() async {
  final s = await AzureSpeechSettings.load();
  if (!s.isSet) return null;
  final client = _client;
  if (client != null && client.key == s.key && client.region == s.region) {
    return client;
  }
  _voices = null;
  return _client = s.client(await azureUsage());
}

Future<SpeechEngine>? _engine;

Future<SpeechEngine?> azureSpeechEngine() async {
  if (await azureSpeechClient() == null) return null;
  return _engine ??= () async {
    final cache = await getApplicationCacheDirectory();
    return AzureSpeechEngine(
      synthesize: (texts, {required voice, voices, pitch = 1, cancel}) async {
        final client = await azureSpeechClient();
        if (client == null) {
          throw SpeechEngineError(
            localizedMessage((l10n) => l10n.azure_fail_key_removed),
          );
        }
        return client.synthesize(
          texts,
          voice: voice,
          voices: voices,
          pitch: pitch,
          cancel: cancel,
        );
      },
      player: MediaKitAzurePlayer(),
      cacheDir: Directory(p.join(cache.path, 'azure_speech')),
    );
  }();
}

final azureFavorites = <Voice>[
  for (final (name, label) in const [
    ('en-US-AvaMultilingualNeural', 'Ava Multilingual'),
    ('en-US-AndrewMultilingualNeural', 'Andrew Multilingual'),
    ('en-US-EmmaMultilingualNeural', 'Emma Multilingual'),
    ('en-US-BrianMultilingualNeural', 'Brian Multilingual'),
    ('zh-CN-XiaoxiaoNeural', '晓晓 · Xiaoxiao'),
    ('zh-CN-YunxiNeural', '云希 · Yunxi'),
    ('zh-CN-XiaochenNeural', '晓辰 · Xiaochen'),
    ('zh-CN-YunjianNeural', '云健 · Yunjian'),
  ])
    _voice(name, name.substring(0, 5), label),
];

Voice? azureVoiceFor(String key) =>
    azureFavorites.where((v) => voiceKey(v['locale']!) == key).firstOrNull;

Voice _voice(String name, String locale, String label) => {
  'engine': 'azure',
  'name': name,
  'locale': locale,
  'label': label,
};

Future<List<AzureVoice>>? _voices;

Future<List<Voice>> azureVoices() async {
  final client = await azureSpeechClient();
  if (client == null) return const [];
  final loading = _voices ??= client.voices();
  try {
    final all = {
      for (final v in await loading)
        if (v.voiceType == 'Neural' && !v.name.contains(':'))
          v.name: _voice(
            v.name,
            v.locale,
            v.localName == v.displayName
                ? v.displayName
                : '${v.localName} · ${v.displayName}',
          ),
    };
    return [
      for (final v in azureFavorites) ?all.remove(v['name']),
      ...all.values.toList()..sort((a, b) => a['name']!.compareTo(b['name']!)),
    ];
  } on SpeechEngineError {
    if (identical(_voices, loading)) _voices = null;
    return azureFavorites;
  }
}
