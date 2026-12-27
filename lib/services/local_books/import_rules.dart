library;

import 'package:mangayomi/services/local_books/local_file_classifier.dart';

final _groups = RegExp(r'\([^)]*\)|\[[^\]]*\]|（[^）]*）|［[^］]*］');
final _corners = RegExp('【[^】]*】');
final _volumeWords = RegExp(
  r'(?:\b(?:vol(?:ume)?|v|book|bk|part|pt|no|ch(?:apter)?|#)\.?\s*)\d+(?:\.\d+)?',
  caseSensitive: false,
);
const _digits = '[0-9０-９〇零一二三四五六七八九十百]+';
final _cjkVolume = RegExp(
  '第\\s*$_digits\\s*[巻卷册冊話话部集]|[巻卷册冊]\\s*$_digits|[上中下][巻卷册冊]',
);
final _trailingNumber = RegExp(r'[\s_.\-]+[0-9０-９]+(?:\.\d+)?$');
final _number = RegExp(r'^[0-9０-９.]*$');
final _edges = RegExp(r'^[\s_.\-:,]+|[\s_.\-:,]+$');

String _stem(String name) {
  final bare = nameWithoutEnding(name).replaceAll(_groups, ' ');
  final stem = _withoutVolume(bare.replaceAll(_corners, ' '));
  return _number.hasMatch(stem) ? _withoutVolume(bare) : stem;
}

String _withoutVolume(String name) {
  var stem = name.replaceAll(_cjkVolume, ' ').replaceAll(_volumeWords, ' ');
  stem = stem.replaceAll(RegExp(r'\s+'), ' ').replaceAll(_edges, '');
  return stem.replaceAll(_trailingNumber, '').replaceAll(_edges, '');
}

String? seriesOf(List<String> names) {
  if (names.length < 2) return null;
  final stems = [for (final name in names) _stem(name)];
  final first = stems.first;
  if (first.isEmpty) return null;
  final same = stems.every((s) => s.toLowerCase() == first.toLowerCase());
  return same ? first : null;
}

String fileSafeName(String name) {
  final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
  return safe.isEmpty ? '_' : safe;
}
