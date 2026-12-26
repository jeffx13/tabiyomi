typedef Voice = Map<String, String>;

String speechLocale(String tag) {
  final parts = tag.replaceAll('_', '-').split('-');
  final language = parts.first.toLowerCase();
  var region = parts
      .skip(1)
      .where((p) => p.length == 2 || (p.length == 3 && int.tryParse(p) != null))
      .firstOrNull
      ?.toUpperCase();
  if (language == 'zh') {
    region ??= parts.any((p) => p.toLowerCase() == 'hant') ? 'TW' : 'CN';
  }
  return region == null ? language : '$language-$region';
}

/// Regions share a voice, except Hong Kong's Chinese, which is Cantonese
String voiceKey(String language) {
  final locale = speechLocale(language).toLowerCase();
  return locale == 'zh-hk' ? 'yue' : locale.split('-').first;
}

bool isCloudVoice(Voice voice) => voice['engine'] == 'azure';

bool isNaturalVoice(Voice voice) =>
    voice['quality'] == 'premium' || voice['quality'] == 'enhanced';

bool sameVoice(Voice a, Voice b) {
  final x = a['identifier'], y = b['identifier'];
  return x != null && y != null
      ? x == y
      : a['name'] == b['name'] && a['locale'] == b['locale'];
}

Voice? bestVoice(List<Voice> voices, String language) {
  final want = language.toLowerCase();
  final base = want.split('-').first;
  String locale(Voice v) => speechLocale(v['locale'] ?? '').toLowerCase();
  int quality(Voice v) => v['quality'] == 'premium' ? 0 : 1;
  int rank(Voice v) => (locale(v) == want ? 0 : 2) + quality(v);
  return ([
        for (final v in voices)
          if (isNaturalVoice(v) &&
              locale(v).split('-').first == base &&
              (base != 'zh' || (locale(v) == 'zh-hk') == (want == 'zh-hk')))
            v,
      ]..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : '${a['name']}'.compareTo('${b['name']}');
      }))
      .firstOrNull;
}
