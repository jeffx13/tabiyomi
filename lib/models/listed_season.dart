import 'dart:convert';
import 'dart:math';

import 'package:mangayomi/models/tracker_ids.dart';

class ListedSeason {
  const ListedSeason({
    this.aniListId,
    this.malId,
    this.bangumiId,
    required this.name,
    this.season,
    required this.begins,
    this.episodes,
    this.byHand = false,
  });

  final int? aniListId;
  final int? malId;
  final int? bangumiId;

  final String name;

  final int? season;

  final int begins;

  final int? episodes;
  final bool byHand;

  int? idOn(int? syncId) => syncId == trackersByName['anilist']
      ? aniListId
      : syncId == trackersByName['mal']
      ? malId
      : syncId == trackersByName['bangumi']
      ? bangumiId
      : null;

  bool isEntry(int? syncId, int? mediaId) =>
      mediaId != null && idOn(syncId) == mediaId;

  ListedSeason withEntry(int syncId, int mediaId, int? episodes) {
    return ListedSeason(
      aniListId: syncId == trackersByName['anilist'] ? mediaId : aniListId,
      malId: syncId == trackersByName['mal'] ? mediaId : malId,
      bangumiId: syncId == trackersByName['bangumi'] ? mediaId : bangumiId,
      name: name,
      season: season,
      begins: begins,
      episodes: (episodes ?? 0) > 0 ? episodes : this.episodes,
      byHand: byHand,
    );
  }

  ListedSeason joinedWith(ListedSeason other) => ListedSeason(
    aniListId: aniListId ?? other.aniListId,
    malId: malId ?? other.malId,
    bangumiId: bangumiId ?? other.bangumiId,
    name: name,
    season: season,
    begins: begins,
    episodes: episodes,
    byHand: byHand,
  );

  ListedSeason asBangumi() => ListedSeason(
    bangumiId: aniListId,
    name: name,
    season: season,
    begins: begins,
    episodes: episodes,
    byHand: byHand,
  );

  ListedSeason beginningAt(int number, {bool byHand = false}) => ListedSeason(
    aniListId: aniListId,
    malId: malId,
    bangumiId: bangumiId,
    name: name,
    season: season,
    begins: number,
    episodes: episodes,
    byHand: byHand,
  );

  static List<ListedSeason> decode(String? kept) => [
    if (kept != null)
      for (final json in (jsonDecode(kept) as List).cast<Map>())
        ListedSeason(
          aniListId: json['id'] as int?,
          malId: json['mal'] as int?,
          bangumiId: json['bgm'] as int?,
          name: json['name'] as String,
          season: json['s'] as int?,
          begins: json['at'] as int,
          episodes: json['n'] as int?,
          byHand: json['set'] == true,
        ),
  ];

  static String? encode(List<ListedSeason> seasons) => seasons.isEmpty
      ? null
      : jsonEncode([
          for (final season in seasons)
            {
              'id': ?season.aniListId,
              'mal': ?season.malId,
              'bgm': ?season.bangumiId,
              'name': season.name,
              's': ?season.season,
              'at': season.begins,
              'n': ?season.episodes,
              if (season.byHand) 'set': true,
            },
        ]);
}

extension ListedSeasons on List<ListedSeason> {
  List<ListedSeason> keeping(List<ListedSeason> kept, int syncId) {
    if (kept.isEmpty) return this;
    ListedSeason? at(List<ListedSeason> seasons, int begins) =>
        seasons.where((season) => season.begins == begins).firstOrNull;
    final theirs =
        syncId == trackersByName['bangumi'] &&
        kept.any((s) => s.aniListId != null || s.malId != null);
    if (theirs && any((s) => at(kept, s.begins) != null)) {
      return [
        for (final season in kept)
          switch (at(this, season.begins)?.idOn(syncId)) {
            final id? => season.withEntry(syncId, id, null),
            null => season,
          },
      ];
    }
    return [
      for (final season in this)
        switch (at(kept, season.begins)) {
          final same? => season.joinedWith(same),
          null => season,
        },
    ];
  }

  int placeOf(num number) =>
      lastIndexWhere((season) => season.begins <= number);

  List<ListedSeason> beginningAt(int place, int number) {
    final shift = number - this[place].begins;
    final moved = [
      ...take(place),
      this[place].beginningAt(number, byHand: true),
    ];
    for (final season in skip(place + 1)) {
      final before = moved.last;
      final follows = switch (before.episodes) {
        final episodes? => before.begins + episodes,
        null => season.begins + shift,
      };
      moved.add(
        season.byHand && season.begins > before.begins
            ? season
            : season.beginningAt(max(follows, before.begins + 1)),
      );
    }
    return moved;
  }

  int? endOf(int place) {
    final end = switch (this[place].episodes) {
      final episodes? => this[place].begins + episodes - 1,
      null => null,
    };
    if (place + 1 == length) return end;
    final next = this[place + 1].begins - 1;
    return end == null || end > next ? next : end;
  }
}
