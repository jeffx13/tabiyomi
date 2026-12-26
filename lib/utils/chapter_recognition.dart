import 'dart:math';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/utils/log/logger.dart';

class ChapterRecognition {
  static const largestChapterNumber = 100000;

  static final _unwanted = RegExp(
    r"\b(?:v|ver|vol|version|volume|season|staffel|saison|temporada|s|t)[^a-z]?[0-9]+",
  );
  static final _unwantedWhiteSpace = RegExp(r"\s(?=extra|special|omake)");
  static final _seasonKeyword = RegExp(
    r"\b(?:staffel|season|saison|temporada|s|t)\s*([0-9]+)",
  );
  static final _episodeKeyword = RegExp(
    r"\b(?:folge|episode|episodio|ep\.?)\s*([0-9]+(?:\.[0-9]+)?)",
  );
  static final _chapterKeyword = RegExp(
    r"(?<![a-z])(?:ch(?:ap(?:ter|itre)?)?|cap(?:[ií]tulo|itolo)?|kapitel)"
    r"(?![a-z])\.?\s*"
    r"([0-9]+)(\.[0-9]+)?(\.?[a-z]+)?",
  );
  static const _figures = r"[0-9]+(?:\.[0-9]+)?|[〇零一二三四五六七八九十百千万萬两兩]+";
  static const _numeral = "($_figures)";
  static final _cjkVolume = RegExp(
    "第\\s*$_numeral\\s*(?:[卷巻]|部(?!分)|季(?!度)|"
    "期(?=[^0-9]*?(?:$_figures)\\s*[話话集回]))|^[卷巻]\\s*$_numeral|"
    "$_numeral\\s*(?:권|부(?![가-힣])|기(?=\\s*(?:$_figures)\\s*화))|"
    "시즌\\s*$_numeral",
  );
  static final _several = RegExp(
    r"((?:\b(?:folge|episode|episodio|ep\.?)|(?<=[0-9])e)\s*)?"
    r"(?<![0-9]|[0-9][./-])([0-9]+)\s*[-~～〜–—]\s*(?:e\.?|ep\.?)?([0-9]+)"
    r"(?![0-9]|[./-][0-9])(?=(\s*集)?)",
  );
  static final _cjkChapter = RegExp(
    "第\\s*$_numeral\\s*(?:[章话話节節]|回(?!合)|集(?![团團]))|"
    "^$_numeral\\s*章|$_numeral\\s*[화장]",
  );
  static final _fullWidth = RegExp("[０-９．]");
  static final _notANumber = RegExp(
    r"[0-9]{4}\s*年(?:\s*[0-9]{1,2}\s*月(?:\s*[0-9]{1,2}\s*[日号號])?)?|"
    r"[0-9]{1,2}\s*月\s*[0-9]{1,2}\s*[日号號]|"
    r"(?<![0-9第])(?:0[1-9]|1[0-2])(?:0[1-9]|[12][0-9]|3[01])\s*期|"
    r"(?<![0-9])(?:19|20)[0-9]{2}[./](?:0?[1-9]|1[0-2])[./]"
    r"(?:0?[1-9]|[12][0-9]|3[01])(?![0-9])|"
    r"(?<![0-9])(?:240|360|480|540|576|720|1080|1440|2160)[pi](?![a-z])|"
    r"(?<![a-z0-9])[248]k(?![a-z])|"
    r"(?<![a-z])(?:epl|ex|sp|ova|oad|ona|ss|pv|cm|ncop|nced)[0-9]+",
  );
  static final _volume = RegExp(r"\bvol(?:ume)?\.?\s*([0-9]+)");
  static final _bareNumber = RegExp(r"([0-9]+)(\.[0-9]+)?(\.?[a-z]+)?");

  static final Set<String> _loggedUnrecognized = {};

  int parseChapterNumber(String mangaTitle, String chapterName) {
    final (season, ep) = rawSeasonAndNumber(mangaTitle, chapterName);
    return _withSeason(season, ep ?? 0).toInt();
  }

  static ({Match at, int first, int last})? _severalIn(String name) {
    for (final match in _several.allMatches(name)) {
      final first = int.parse(match.group(2)!),
          last = int.parse(match.group(3)!);
      final episodes = match.group(1) != null || match.group(4) != null;
      if (episodes ? last > first : first >= 10 && last == first + 1) {
        return (at: match, first: first, last: last);
      }
    }
    return null;
  }

  Iterable<double> numbersOf(String mangaTitle, Chapter chapter) {
    final number = seasonAndNumberOf(mangaTitle, chapter).$2;
    if (number == null) return const [];
    final several = chapter.number != null
        ? null
        : _severalIn(_own(mangaTitle, chapter.name ?? ''));
    return several == null || several.last != number
        ? [number]
        : [for (var n = several.first; n <= several.last; n++) n.toDouble()];
  }

  static String _own(String mangaTitle, String chapterName) => chapterName
      .replaceAllMapped(
        _fullWidth,
        (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xFEE0),
      )
      .toLowerCase()
      .replaceAll(mangaTitle.toLowerCase(), '')
      .trim();

  (int, double?) seasonAndNumberOf(String mangaTitle, Chapter chapter) =>
      chapter.number != null
      ? (0, chapter.number)
      : rawSeasonAndNumber(mangaTitle, chapter.name ?? '');

  List<Chapter> sameAs(
    Chapter other,
    String otherTitle,
    String title,
    Iterable<Chapter> rows, {
    required bool seasons,
  }) {
    bool counts(Chapter c, String name) =>
        !(c.isExtra ?? false) && !namesSpecial(name, c.name ?? '');
    (int, double?) read(Chapter c, String name) {
      final (season, number) = seasonAndNumberOf(name, c);
      return (seasons ? season : 0, number);
    }

    final (season, number) = read(other, otherTitle);
    if (number == null || !counts(other, otherTitle)) return const [];
    final own = [
      for (final c in rows)
        if (counts(c, title)) (c, read(c, title)),
    ];
    final latest = own.fold(0, (most, row) => max(most, row.$2.$1));
    final found = [
      for (final (c, (s, n)) in own)
        if (n == number &&
            (s == season ||
                (s == 0 && latest == 0) ||
                (season == 0 && s == latest)))
          c,
    ];
    return found.map((c) => c.scanlator ?? '').toSet().length == found.length
        ? found
        : const [];
  }

  String? chapterIdentityKey(
    String mangaTitle,
    String chapterName, [
    String? scanlator,
  ]) {
    final (season, ep) = rawSeasonAndNumber(mangaTitle, chapterName);
    if (ep == null || ep <= 0 || ep >= largestChapterNumber) return null;
    final volume = int.tryParse(
      _volume
              .firstMatch(
                chapterName.toLowerCase().replaceAll(
                  mangaTitle.toLowerCase(),
                  '',
                ),
              )
              ?.group(1) ??
          '',
    );
    return '$season::$ep::${scanlator ?? ''}${volume == null ? '' : '::v$volume'}';
  }

  String? sameChapterKey(
    String mangaTitle,
    String chapterName, [
    String? scanlator,
  ]) {
    final key = chapterIdentityKey(mangaTitle, chapterName, scanlator);
    return key == null ? null : '$key::${plainName(chapterName)}';
  }

  static final _special = RegExp(
    r'\b(?:specials?|sp[0-9]*|ova|ona|oad|movie|recap|pv|trailer|preview|omake|'
    r'ncop|nced|extra)\b|番外|特别|特別|总集|總集|剧场版|劇場版|预告|預告|花絮|'
    r'스페셜|극장판|특별',
  );

  static bool namesSpecial(String mangaTitle, String name) {
    final own = name.toLowerCase().replaceAll(mangaTitle.toLowerCase(), '');
    final special = _special.firstMatch(own);
    if (special == null) return false;
    final episode =
        _episodeKeyword.firstMatch(own) ?? _cjkChapter.firstMatch(own);
    return episode == null || special.start < episode.start;
  }

  static const _trailerWord =
      r'(?:(?:预告|預告|予告)[片編编]?(?!\p{L})|'
      r'\b(?:trailers?|teasers?|pv)(?![a-z])'
      r'(?=\s*#?[0-9]*\s*(?:$|[^\p{L}\p{N}\s])))';
  static final _trailer = RegExp(_trailerWord, unicode: true);
  static final _trailerBadge = RegExp('^$_trailerWord', unicode: true);
  static final _bracketedTrailer = RegExp(
    '[(（\\[【「]\\s*$_trailerWord\\s*#?[0-9]*\\s*[)）\\]】」]',
    unicode: true,
    caseSensitive: false,
  );
  static final _countedEpisode = RegExp(
    '第\\s*$_numeral\\s*[集话話回期]|[0-9]+(?:\\.[0-9]+)?\\s*[集话話回期]?',
  );

  static bool namesTrailer(String mangaTitle, String name, String badge) {
    if (_trailerBadge.hasMatch(badge.trim().toLowerCase())) return true;
    final own = name.toLowerCase().replaceAll(mangaTitle.toLowerCase(), '');
    if (_bracketedTrailer.hasMatch(own)) return true;
    final word = _trailer.firstMatch(own);
    if (word == null) return false;
    final before = own.substring(0, word.start);
    final episode = _countedEpisode.allMatches(before).lastOrNull;
    return episode == null || plainName(before.substring(episode.end)).isEmpty;
  }

  static String withoutTrailerMark(String name) =>
      name.replaceFirst(_bracketedTrailer, ' ').replaceAll(_spaces, ' ').trim();

  static final _spaces = RegExp(r'\s+');
  static final _notWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  static String plainName(String name) =>
      name.toLowerCase().replaceAll(_notWord, '');

  (int, double?) rawSeasonAndNumber(String mangaTitle, String chapterName) {
    final own = _own(mangaTitle, chapterName);
    final name =
        switch (_severalIn(own)) {
              null => own,
              (:final at, first: _, :final last) => own.replaceRange(
                at.start,
                at.end,
                '${at.group(1) ?? ''}$last',
              ),
            }
            .replaceAll(',', '.')
            .replaceAll('-', '.')
            .replaceAll(_unwantedWhiteSpace, '');

    final volumeNumber = _marked(_cjkVolume.firstMatch(name))?.toInt();
    final season =
        int.tryParse(_seasonKeyword.firstMatch(name)?.group(1) ?? '') ??
        volumeNumber ??
        0;

    final epMatch = _episodeKeyword.firstMatch(name);
    final chapterMatch = _chapterKeyword.firstMatch(name);
    if (epMatch != null &&
        (chapterMatch == null || epMatch.start < chapterMatch.start)) {
      return (season, double.parse(epMatch.group(1)!));
    }
    if (chapterMatch != null) return (season, _fromMatch(chapterMatch));
    final unvolumed = name
        .replaceAll(_notANumber, ' ')
        .replaceAll(_cjkVolume, '')
        .trim();
    final cjk = _cjkChapter.firstMatch(unvolumed);
    final bare = _bareNumber.firstMatch(unvolumed);
    if (cjk != null && (bare == null || bare.start >= cjk.start)) {
      return (season, _marked(cjk)!);
    }

    final ep = switch (_bareNumber.firstMatch(
      unvolumed.replaceAll(_unwanted, ''),
    )) {
      null => null,
      final match => _fromMatch(match),
    };
    if (ep == null && volumeNumber != null) {
      return (0, volumeNumber.toDouble());
    }
    if (ep == null && _loggedUnrecognized.add('$mangaTitle|$chapterName')) {
      AppLogger.log(
        'ChapterRecognition: no number detected in "$chapterName" (manga: "$mangaTitle")',
        logLevel: LogLevel.warning,
      );
    }
    return (season, ep);
  }

  double? _marked(RegExpMatch? match) {
    if (match == null) return null;
    final numeral = [for (var i = 1; i <= match.groupCount; i++) match.group(i)]
        .nonNulls
        .first;
    return double.tryParse(numeral) ?? chineseNumber(numeral).toDouble();
  }

  static const _chineseDigits = '〇一二三四五六七八九';
  static const _chineseUnits = {'十': 10, '百': 100, '千': 1000};

  static int chineseNumber(String numeral) {
    var number = 0, section = 0, digit = 0;
    final plain = !numeral.contains(RegExp('[十百千万萬]'));
    for (final c in numeral.split('')) {
      if (_chineseUnits[c] case final unit?) {
        section += (digit == 0 ? 1 : digit) * unit;
        digit = 0;
      } else if (c == '万' || c == '萬') {
        number = (section + digit) * 10000;
        section = digit = 0;
      } else {
        final value = switch (c) {
          '零' => 0,
          '两' || '兩' => 2,
          _ => _chineseDigits.indexOf(c),
        };
        digit = plain ? digit * 10 + value : value;
      }
    }
    return number + section + digit;
  }

  double _withSeason(int season, double ep) =>
      season > 0 ? season * 100000 + ep : ep;

  double _fromMatch(Match match) {
    final base = double.parse(match.group(1)!);
    return base + _decimalAddition(match.group(2), match.group(3));
  }

  double _decimalAddition(String? decimal, String? alpha) {
    if (decimal != null && decimal.isNotEmpty) return double.parse(decimal);
    if (alpha != null && alpha.isNotEmpty) {
      if (alpha.contains("extra")) {
        return 0.99;
      }
      if (alpha.contains("omake")) {
        return 0.98;
      }
      if (alpha.contains("special")) {
        return 0.97;
      }
      final trimmedAlpha = alpha.replaceFirst('.', '');
      if (trimmedAlpha.length == 1) {
        return _parseAlphaPostFix(trimmedAlpha[0]);
      }
    }

    return 0.0;
  }

  double _parseAlphaPostFix(String alpha) {
    final number = alpha.codeUnitAt(0) - ('a'.codeUnitAt(0) - 1);
    if (number >= 10) return 0.0;
    return number / 10.0;
  }
}
