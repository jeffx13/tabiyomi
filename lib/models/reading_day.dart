import 'dart:math';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/manga.dart';

part 'reading_day.g.dart';

/// Only the owning device adds to a row, so rows can be summed
@collection
@Name('ReadingDay')
class ReadingDay {
  Id? id;

  @Index()
  int? clientId;

  @Index()
  int day;

  @enumerated
  ItemType itemType;

  String name;
  String? source;
  String? link;
  String lang;

  bool audio;

  int seconds;

  int characters;
  int words;

  List<String> episodes;

  @Index()
  int? updatedAt;

  bool own;

  ReadingDay({
    this.id = Isar.autoIncrement,
    this.clientId,
    required this.day,
    this.itemType = ItemType.manga,
    this.name = '',
    this.source,
    this.link,
    this.lang = '',
    this.audio = false,
    this.seconds = 0,
    this.characters = 0,
    this.words = 0,
    this.episodes = const [],
    this.updatedAt,
    this.own = false,
  });

  static int dayOf(DateTime time) =>
      time.year * 10000 + time.month * 100 + time.day;

  static DateTime dateOf(int day) =>
      DateTime(day ~/ 10000, day ~/ 100 % 100, day % 100);

  ReadingDay.fromJson(Map<String, dynamic> json)
    : this(
        clientId: json['clientId'],
        day: json['day'] ?? 0,
        itemType: ItemType.values[json['itemType'] ?? 0],
        name: json['name'] ?? '',
        source: json['source'],
        link: json['link'],
        lang: json['lang'] ?? '',
        audio: json['audio'] ?? false,
        seconds: json['seconds'] ?? 0,
        characters: json['characters'] ?? 0,
        words: json['words'] ?? 0,
        episodes: (json['episodes'] as List?)?.cast<String>().toList() ?? [],
        updatedAt: json['updatedAt'],
      );

  bool takeCounts(ReadingDay other) {
    final before = (seconds, characters, words, episodes.length);
    seconds = max(seconds, other.seconds);
    characters = max(characters, other.characters);
    words = max(words, other.words);
    episodes = {...episodes, ...other.episodes}.toList();
    return before != (seconds, characters, words, episodes.length);
  }

  Map<String, dynamic> toJson() => {
    'clientId': clientId,
    'day': day,
    'itemType': itemType.index,
    'name': name,
    'source': source,
    'link': link,
    'lang': lang,
    'audio': audio,
    'seconds': seconds,
    'characters': characters,
    'words': words,
    'episodes': episodes,
    'updatedAt': updatedAt ?? 0,
  };
}
