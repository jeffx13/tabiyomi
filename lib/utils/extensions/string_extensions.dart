import 'package:html/parser.dart' show parseFragment;

const maxFileNameStemBytes = 230;

extension StringExtensions on String {
  String substringAfter(String pattern) {
    final startIndex = indexOf(pattern);
    if (startIndex == -1) return substring(0);

    final start = startIndex + pattern.length;
    return substring(start);
  }

  String substringBefore(String pattern) {
    final endIndex = indexOf(pattern);
    if (endIndex == -1) return substring(0);

    return substring(0, endIndex);
  }

  String substringBeforeLast(String pattern) {
    final endIndex = lastIndexOf(pattern);
    if (endIndex == -1) return substring(0);

    return substring(0, endIndex);
  }

  String replaceForbiddenCharacters(String source) {
    return replaceAll(
      RegExp(r'[\\/:*?"<>|\0]|(^CON$|^PRN$|^AUX$|^NUL$|^COM[1-9]$|^LPT[1-9]$)'),
      source,
    ).limitUtf8Bytes(maxFileNameStemBytes);
  }

  String limitUtf8Bytes(int maxBytes) {
    var bytes = 0;
    var end = 0;
    for (final rune in runes) {
      bytes += rune < 0x80
          ? 1
          : rune < 0x800
          ? 2
          : rune < 0x10000
          ? 3
          : 4;
      if (bytes > maxBytes) return substring(0, end);
      end += rune > 0xFFFF ? 2 : 1;
    }
    return this;
  }

  String atSite(String? site) {
    final base = (site ?? '').replaceFirst(RegExp(r'/+$'), '');
    final path = getUrlWithoutDomain;
    return path.startsWith(RegExp('/|http')) ? '$base$path' : '$base/$path';
  }

  String get getUrlWithoutDomain {
    try {
      final uri = Uri.parse(replaceAll(' ', '%20'));
      String out = uri.path;
      if (uri.query.isNotEmpty) {
        out += '?${uri.query}';
      }
      if (uri.fragment.isNotEmpty) {
        out += '#${uri.fragment}';
      }
      return out.isEmpty ? this : out;
    } catch (_) {
      return this;
    }
  }

  String htmlToPlainText() {
    if (trim().isEmpty) return '';
    final withBreaks = replaceAll(
      RegExp(r'<br\s*/?>', caseSensitive: false),
      ' ',
    );
    final text = parseFragment(withBreaks).text ?? '';
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  bool isMediaVideo() {
    final lower = (Uri.tryParse(this)?.path ?? this).toLowerCase();
    return const [
      "3gp",
      "avi",
      "mpg",
      "mpeg",
      "webm",
      "ogg",
      "flv",
      "m4v",
      "mvp",
      "mp4",
      "wmv",
      "mkv",
      "mov",
    ].any((extension) => lower.endsWith(".$extension"));
  }
}

extension DefaultValueExtension on String? {
  String? trimmedOrDefault(String? defaultValue) {
    if (this?.trim().isNotEmpty ?? false) {
      return this!.trim();
    }
    return defaultValue;
  }
}
