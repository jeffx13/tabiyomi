import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

class _WordSet {
  final List<String> words;
  late final List<String> _lowerWords;

  _WordSet(this.words) {
    _lowerWords = words.map((w) => w.toLowerCase()).toList();
  }

  bool matchesUnit(String lowerDate, List<String> tokens) {
    for (final word in _lowerWords) {
      if (word.runes.any((r) => r > 0x24F)) {
        if (lowerDate.contains(word)) return true;
      } else if (word.length <= 2) {
        if (tokens.contains(word)) return true;
      } else if (tokens.any((t) => t.startsWith(word))) {
        return true;
      }
    }
    return false;
  }

  bool startsWith(String dateString) {
    final lower = dateString.toLowerCase();
    for (final word in _lowerWords) {
      if (lower.startsWith(word)) return true;
    }
    return false;
  }

  bool endsWith(String dateString) {
    final lower = dateString.toLowerCase();
    for (final word in _lowerWords) {
      if (lower.endsWith(word)) return true;
    }
    return false;
  }
}

final Set<String> _initializedLocales = {};

typedef DateShape = (String format, String locale);

/// '' for unreadable dates, the caller then keeps the stored one
List parseDates(List value, String dateFormat, String dateFormatLocale) {
  final val = [for (final e in value) e?.toString().trim() ?? ''];
  if (val.every((s) => s.isEmpty)) return [];

  DateShape? guessed;
  return [
    for (final date in val)
      date.isEmpty
          ? ''
          : parseChapterDate(
              date,
              dateFormat,
              dateFormatLocale,
              (shape) => guessed = shape,
              guessed: guessed,
            ),
  ];
}

final RegExp _digitsOnlyRegExp = RegExp(r'^\d+$');
final RegExp _digitsRegExp = RegExp(r'\d+');
final RegExp _oneRegExp = RegExp(r'\ban?\b');
final RegExp _ordinalRegExp = RegExp(
  r'(\d+)(st|nd|rd|th)\b',
  caseSensitive: false,
);
final RegExp _hasLettersRegExp = RegExp(r'\p{L}', unicode: true);
final RegExp _wordRegExp = RegExp(r'[\p{L}\p{M}]+', unicode: true);

final _WordSet _yesterdayWords = _WordSet([
  'yesterday',
  'ayer',
  'hier',
  'ieri',
  'gestern',
  'dün',
  'kemarin',
  'يوم واحد',
  'أمس',
  '昨天',
  'hôm qua',
]);
final _WordSet _todayWords = _WordSet([
  'today',
  'hoy',
  "aujourd'hui",
  'oggi',
  'heute',
  'bugün',
  'hari ini',
  'اليوم',
  '今天',
  'hôm nay',
]);
final _WordSet _twoDaysAgoWords = _WordSet([
  'يومين',
  'anteayer',
  'avant-hier',
  "l'altro ieri",
  'vorgestern',
  '前天',
  'hôm kia',
]);
final _WordSet _agoSuffixWords = _WordSet([
  'ago',
  'atrás',
  'önce',
  'قبل',
  'fa',
  'vor',
  'trước',
  '前',
  '전',
]);
final _WordSet _agoPrefixWords = _WordSet(['hace', 'il y a', 'vor']);

final _WordSet _daysWords = _WordSet([
  'hari',
  'gün',
  'jour',
  'día',
  'dia',
  'day',
  'วัน',
  'ngày',
  'giorni',
  'giorno',
  'أيام',
  '天',
  '日',
  '일',
  'd',
  'tage',
  'tag',
]);
final _WordSet _hoursWords = _WordSet([
  'jam',
  'saat',
  'heure',
  'hora',
  'hour',
  'ชั่วโมง',
  'giờ',
  'ore',
  'ساعة',
  '小时',
  '小時',
  '時間',
  '시간',
  'h',
  'hr',
  'hrs',
  'stunden',
  'stunde',
]);
final _WordSet _minutesWords = _WordSet([
  'menit',
  'dakika',
  'min',
  'minute',
  'minuto',
  'นาที',
  'دقائق',
  '分',
  '분',
  'm',
  'minuten',
]);
final _WordSet _secondsWords = _WordSet([
  'detik',
  'segundo',
  'second',
  'วินาที',
  '秒',
  '초',
  'sec',
  's',
  'sekunden',
]);
final _WordSet _weeksWords = _WordSet([
  'week',
  'semana',
  'semaine',
  'woche',
  'settimana',
  'settimane',
  'tuần',
  '周',
  '週',
  '주',
  'w',
  'wk',
  'wks',
]);
final _WordSet _monthsWords = _WordSet([
  'month',
  'mes',
  'mois',
  'monat',
  'mese',
  'tháng',
  'mês',
  '个月',
  '個月',
  'か月',
  'ヶ月',
  'ヵ月',
  '개월',
  '달',
  'mo',
  'mos',
]);
final _WordSet _yearsWords = _WordSet([
  'year',
  'año',
  'an',
  'ans',
  'jahr',
  'anno',
  'anni',
  'năm',
  'ano',
  '年',
  '년',
  'yr',
  'yrs',
]);

final Map<String, DateFormat> _dateFormatCache = {};
final Set<String> _unreadableShapes = {};

DateFormat? _tryGetDateFormat(String pattern, String locale) {
  final key = '$pattern|$locale';
  final cached = _dateFormatCache[key];
  if (cached != null) return cached;
  try {
    if (locale.isNotEmpty && !_initializedLocales.contains(locale)) {
      try {
        initializeDateFormatting(locale);
      } catch (_) {}
      _initializedLocales.add(locale);
    }
    final format = DateFormat(pattern, locale.isEmpty ? null : locale);
    if (_dateFormatCache.length > 500) {
      _dateFormatCache.clear();
    }
    _dateFormatCache[key] = format;
    return format;
  } catch (_) {
    return null;
  }
}

int _parseRelativeDate(String date, String lowerDate, DateTime cal) {
  final match = _digitsRegExp.firstMatch(date);
  final number = match == null
      ? (_oneRegExp.hasMatch(lowerDate) ? 1 : null)
      : int.tryParse(match.group(0)!);
  if (number == null) return 0;
  final tokens = _wordRegExp
      .allMatches(lowerDate)
      .map((m) => m.group(0)!)
      .toList();

  if (_daysWords.matchesUnit(lowerDate, tokens)) {
    return cal.subtract(Duration(days: number)).millisecondsSinceEpoch;
  } else if (_hoursWords.matchesUnit(lowerDate, tokens)) {
    return cal.subtract(Duration(hours: number)).millisecondsSinceEpoch;
  } else if (_minutesWords.matchesUnit(lowerDate, tokens)) {
    return cal.subtract(Duration(minutes: number)).millisecondsSinceEpoch;
  } else if (_secondsWords.matchesUnit(lowerDate, tokens)) {
    return cal.subtract(Duration(seconds: number)).millisecondsSinceEpoch;
  } else if (_weeksWords.matchesUnit(lowerDate, tokens)) {
    return cal.subtract(Duration(days: number * 7)).millisecondsSinceEpoch;
  } else if (_monthsWords.matchesUnit(lowerDate, tokens)) {
    return cal.subtract(Duration(days: number * 30)).millisecondsSinceEpoch;
  } else if (_yearsWords.matchesUnit(lowerDate, tokens)) {
    return cal.subtract(Duration(days: number * 365)).millisecondsSinceEpoch;
  } else {
    return 0;
  }
}

/// A loose parse turns month 25 into two years later
DateTime _dateIn(DateFormat format, String text) {
  for (var end = text.length; ; end--) {
    try {
      return format.parseStrict(text.substring(0, end));
    } on FormatException catch (e) {
      if (!e.message.startsWith('Characters remaining')) rethrow;
    }
  }
}

String parseChapterDate(
  String date,
  String dateFormat,
  String dateFormatLocale,
  void Function(DateShape shape) onGuess, {
  DateShape? guessed,
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final trimmedDate = date.trim();
  if (trimmedDate.isEmpty) return '';

  if (_digitsOnlyRegExp.hasMatch(trimmedDate)) {
    final timestamp = int.tryParse(trimmedDate);
    if (timestamp != null) {
      if (trimmedDate.length == 10) {
        return (timestamp * 1000).toString();
      } else if (trimmedDate.length >= 12 && trimmedDate.length <= 14) {
        return timestamp.toString();
      }
    }
  }

  if (trimmedDate.contains('T')) {
    final isoDate = DateTime.tryParse(trimmedDate);
    if (isoDate != null) {
      return isoDate.millisecondsSinceEpoch.toString();
    }
  }

  final lowerDate = trimmedDate.toLowerCase();

  if (_todayWords.startsWith(lowerDate)) {
    return DateTime(
      clock.year,
      clock.month,
      clock.day,
    ).millisecondsSinceEpoch.toString();
  }
  if (_yesterdayWords.startsWith(lowerDate)) {
    return DateTime(
      clock.year,
      clock.month,
      clock.day - 1,
    ).millisecondsSinceEpoch.toString();
  }
  if (_twoDaysAgoWords.startsWith(lowerDate)) {
    return DateTime(
      clock.year,
      clock.month,
      clock.day - 2,
    ).millisecondsSinceEpoch.toString();
  }
  if (_agoSuffixWords.endsWith(lowerDate) ||
      _agoPrefixWords.startsWith(lowerDate)) {
    final rel = _parseRelativeDate(trimmedDate, lowerDate, clock);
    if (rel > 0) return rel.toString();
  }

  final cleanedDate = _ordinalRegExp.hasMatch(trimmedDate)
      ? trimmedDate.replaceAllMapped(_ordinalRegExp, (m) => m.group(1)!)
      : trimmedDate;

  for (final (format, locale) in [
    if (dateFormat.isNotEmpty) (dateFormat, dateFormatLocale),
    ?guessed,
  ]) {
    final formatter = _tryGetDateFormat(format, locale);
    if (formatter == null) continue;
    try {
      return _dateIn(formatter, cleanedDate).millisecondsSinceEpoch.toString();
    } catch (_) {}
  }

  String? tried(List<String> formats, String locale) {
    for (final format in formats) {
      final formatter = _tryGetDateFormat(format, locale);
      if (formatter == null) continue;
      try {
        final ms = _dateIn(
          formatter,
          cleanedDate,
        ).millisecondsSinceEpoch.toString();
        onGuess((format, locale));
        return ms;
      } catch (_) {}
    }
    return null;
  }

  final hasLetters = _hasLettersRegExp.hasMatch(cleanedDate);

  if (!hasLetters) {
    if (tried(_numericDateFormats, 'en') case final ms?) return ms;
  } else {
    final seenLocales = <String>{};

    for (final locale in [
      if (dateFormatLocale.isNotEmpty) dateFormatLocale,
      ..._commonLocales,
    ]) {
      if (!seenLocales.add(locale)) continue;
      if (tried(_textualDateFormats, locale) case final ms?) return ms;
    }

    final shape = cleanedDate.replaceAll(_digitsRegExp, '0');
    if (!_unreadableShapes.contains(shape)) {
      for (final locale in DateFormat.allLocalesWithSymbols()) {
        if (!seenLocales.add(locale)) continue;
        if (tried(_textualDateFormats, locale) case final ms?) return ms;
      }
      _unreadableShapes.add(shape);
    }
  }

  final rel = _parseRelativeDate(trimmedDate, lowerDate, clock);
  if (rel > 0) return rel.toString();

  final isoDate = DateTime.tryParse(trimmedDate);
  if (isoDate != null) {
    return isoDate.millisecondsSinceEpoch.toString();
  }

  return '';
}

const List<String> _commonLocales = [
  'en',
  'en_US',
  'es',
  'fr',
  'pt',
  'pt_BR',
  'id',
  'it',
  'ru',
  'de',
  'tr',
  'vi',
  'ar',
  'ja',
  'ko',
  'zh',
  'th',
  'pl',
];

const List<String> _numericDateFormats = [
  'yyyy-MM-dd',
  'dd/MM/yyyy',
  'MM/dd/yyyy',
  'yyyy/MM/dd',
  'dd-MM-yyyy',
  'MM-dd-yyyy',
  'dd.MM.yyyy',
  'MM.dd.yyyy',
  'yyyy.MM.dd',
  'd/M/yyyy',
  'M/d/yyyy',
  'yyyy/M/d',
  'd-M-yyyy',
  'M-d-yyyy',
  'yyyy-M-d',
  'd.M.yyyy',
  'M.d.yyyy',
  'yyyy.M.d',
  'dd/mm/yyyy',
];

const List<String> _textualDateFormats = [
  'dd MMMM yyyy',
  'MMMM dd, yyyy',
  'yyyy MMMM dd',
  'dd MMM yyyy',
  'MMM dd yyyy',
  'yyyy MMM dd',
  'dd MMMM, yyyy',
  'yyyy, MMMM dd',
  'MMMM dd yyyy',
  'MMM dd, yyyy',
  'dd LLLL yyyy',
  'LLLL dd, yyyy',
  'yyyy LLLL dd',
  'LLLL dd yyyy',
  'MMMMM dd, yyyy',
  'MMM d, yyy',
  'MMM d, yyyy',
  'd MMMM yyyy',
  "dd 'de' MMMM 'de' yyyy",
  "d MMMM'،' yyyy",
  "yyyy'年'M'月'd",
  'd MMMM, yyyy',
  "dd 'de' MMMMM 'de' yyyy",
  'dd MMMMM, yyyy',
  'MMMM d, yyyy',
  'MMM dd,yyyy',
];
