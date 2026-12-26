library;

import 'package:flutter/services.dart';
import 'package:mangayomi/services/book_voice/line_up.dart';
import 'package:mangayomi/utils/platform_utils.dart';

enum ListenFault { system, language, model, sound, stopped, nothing }

class ListenError implements Exception {
  const ListenError(this.fault, [this.detail]);

  final ListenFault fault;
  final String? detail;

  @override
  String toString() => detail ?? fault.name;
}

abstract final class HeardText {
  static const channel = MethodChannel('com.kodjodevf.mangayomi.heard_text');

  static Future<List<String>> languages() async {
    if (!isIOS && !isMacOS) return const [];
    try {
      return await channel.invokeListMethod<String>('languages') ?? const [];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  static void Function(double part)? _onModel;
  static void Function(String path, List<HeardWord> words)? _onHeard;

  static void _listen() => channel.setMethodCallHandler((call) async {
    if (call.method == 'model') {
      _onModel?.call((call.arguments as num).toDouble());
    } else if (call.method == 'heard') {
      final said = call.arguments as Map;
      _onHeard?.call(said['path'] as String, [
        for (final piece in said['pieces'] as List)
          (
            text: (piece as Map)['text'] as String,
            from: ((piece['from'] as num) * 1000).round(),
            to: ((piece['to'] as num) * 1000).round(),
          ),
      ]);
    }
  });

  static Future<T?> _ask<T>(String method, [Object? arguments]) async {
    try {
      return await channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (error) {
      throw ListenError(
        ListenFault.values.asNameMap()[error.code] ?? ListenFault.sound,
        error.message,
      );
    }
  }

  static Future<void> prepare(
    String language, {
    required void Function(double part) onModel,
  }) async {
    _listen();
    _onModel = onModel;
    try {
      await _ask<void>('prepare', {'language': language});
    } on ListenError catch (error) {
      if (error.fault != ListenFault.sound) rethrow;
      throw ListenError(ListenFault.model, error.detail);
    }
  }

  static Future<Duration> hear(
    String path, {
    required String language,
    required Duration from,
    Duration? to,
    required void Function(List<HeardWord> words) onWords,
  }) async {
    _listen();
    _onHeard = (file, words) {
      if (file == path) onWords(words);
    };
    final reached = await _ask<double>('hear', {
      'path': path,
      'language': language,
      'from': from.inMilliseconds / 1000,
      if (to != null) 'to': to.inMilliseconds / 1000,
    });
    return Duration(milliseconds: ((reached ?? 0) * 1000).round());
  }

  static Future<void> stop() async {
    try {
      await channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      return;
    }
  }
}

String? listeningLanguage(
  List<String> available,
  String wanted, {
  bool traditional = false,
}) {
  final tag = wanted.replaceAll('_', '-').toLowerCase();
  if (tag.isEmpty) return null;
  for (final one in available) {
    if (one.toLowerCase() == tag) return one;
  }
  final language = tag.split('-').first;
  final region = switch (language) {
    'en' => 'us',
    'zh' =>
      traditional || tag.contains('hant') || tag.endsWith('-tw') ? 'tw' : 'cn',
    'pt' => 'br',
    'ja' => 'jp',
    'ko' => 'kr',
    _ => language,
  };
  final same = [
    for (final one in available)
      if (one.toLowerCase().split('-').first == language) one,
  ];
  return same.where((o) => o.toLowerCase().endsWith('-$region')).firstOrNull ??
      same.firstOrNull;
}
