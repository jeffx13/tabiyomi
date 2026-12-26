library;

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/services/discovery/title_match.dart';
import 'package:mangayomi/services/episode_match.dart';
import 'package:mangayomi/services/filler/filler_list.dart';
import 'package:mangayomi/utils/chapter_order.dart';

typedef TitleNumbers = ({Set<int> numbers, bool whole});

TitleNumbers? titleNumbers(String title, Iterable<Chapter> chapters) {
  final numbers = <int>{};
  final seasons = <int>{};
  final releases = <String>{};
  final twice = <int>{};
  for (final chapter in chapters) {
    final episode = countedEpisode(title, chapter);
    if (episode == null) continue;
    final (:season, :number) = episode;
    if (season > 0) seasons.add(season);
    final editions = ChapterOrder.editionsOf(
      (chapter.name ?? '').toLowerCase(),
    );
    if (!releases.add('$number|${chapter.scanlator}|$editions')) {
      twice.add(number);
    }
    numbers.add(number);
  }
  final prologue = numbers.remove(0);
  if (numbers.isEmpty ||
      twice.length > 1 && twice.length > numbers.length ~/ 50) {
    return null;
  }
  final key = showKey(title);
  return (
    numbers: numbers,
    whole:
        prologue ||
        key.season > 1 ||
        key.part > 1 ||
        seasons.length > 1 ||
        seasons.any((season) => season > 1),
  );
}

ShowKey _key(String name) => showKey(name.replaceAll('×', ' x '));

final _alias = RegExp(r'^(.+?)\s*\((.*[^0-9].*)\)\s*$');
final _year = RegExp(r'\s*\((?:19|20)[0-9]{2}\)\s*$');

List<FillerListing> fillerCandidates(
  Iterable<String> names,
  List<FillerListing> shows,
) {
  final own = _key(names.first);
  final keys = {
    for (final name in names)
      if (_key(name) case final key
          when key.name.isNotEmpty &&
              (own.season == 1 && own.part == 1 ||
                  key.season == own.season && key.part == own.part))
        key,
  };
  String main(FillerListing show) =>
      _alias.firstMatch(show.name)?.group(1) ?? show.name;

  final dated = {
    for (final name in names)
      if (_year.hasMatch(name)) _key(name),
  };
  final exact = [
    for (final show in shows)
      if (dated.contains(_key(main(show)))) show,
  ];
  if (exact.isNotEmpty) return exact;

  final found = [
    for (final show in shows)
      if (keys.contains(_key(main(show))) ||
          keys.contains(_key(main(show).replaceFirst(_year, ''))))
        show,
  ];
  if (found.isNotEmpty) return found;
  return [
    for (final show in shows)
      if (_alias.firstMatch(show.name)?.group(2) case final alias?
          when keys.contains(_key(alias)))
        show,
  ];
}

bool fillerFits(
  TitleNumbers title,
  FillerEpisodes show, {
  required DateTime now,
}) {
  final (:numbers, :whole) = title;
  final beyond = numbers.where((n) => n > show.count).length;
  if (whole) return beyond == 0 && numbers.length == show.count;
  final running =
      show.lastAired != null && now.difference(show.lastAired!).inDays < 90;
  final spare = running ? 3 : 1;
  return beyond < numbers.length &&
      beyond <= spare &&
      numbers.every((n) => n <= show.count + spare);
}
