import 'dart:math';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/reading_day.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/utils/client_id.dart';

class ReadingDayRepository {
  Stream<List<ReadingDay>> watchDays() =>
      isar.readingDays.where().dayGreaterThan(0).live();

  List<ReadingDay> getAll() => isar.readingDays.where().findAllSync();

  List<ReadingDay> getChangedSince(int since) => isar.readingDays
      .where()
      .updatedAtGreaterThan(since, include: true)
      .findAllSync();

  ReadingDay? getByClientId(int clientId) =>
      isar.readingDays.where().clientIdEqualTo(clientId).findFirstSync();

  List<ReadingDay> keptOf(ItemType itemType) => isar.readingDays
      .where()
      .dayEqualTo(0)
      .filter()
      .itemTypeEqualTo(itemType)
      .findAllSync();

  List<ReadingDay> _kept(Manga manga) {
    final kept = isar.readingDays.where().dayEqualTo(0).filter();
    return (manga.link ?? '').isEmpty
        ? kept.clientIdEqualTo(manga.clientId).findAllSync()
        : kept
              .itemTypeEqualTo(manga.itemType)
              .sourceEqualTo(manga.source)
              .langEqualTo(manga.lang ?? '')
              .linkEqualTo(manga.link)
              .findAllSync();
  }

  int secondsKept(Manga manga) =>
      _kept(manga).fold(0, (most, row) => max(most, row.seconds));

  void keepSync(Manga manga, int seconds) {
    final ownId = (manga.link ?? '').isEmpty ? manga.clientId : null;
    final row =
        _kept(manga).where((row) => row.own || ownId != null).firstOrNull ??
        ReadingDay(
          clientId: ownId ?? generateClientId(),
          day: 0,
          itemType: manga.itemType,
          name: manga.name ?? '',
          source: manga.source,
          link: manga.link,
          lang: manga.lang ?? '',
          own: true,
        );
    if (seconds <= row.seconds) return;
    isar.readingDays.putSync(
      row
        ..seconds = seconds
        ..updatedAt = DateTime.now().millisecondsSinceEpoch,
    );
  }

  void followTitleSync(
    ({String? name, String? source, String? lang, String? link}) from,
    Manga to, {
    bool ownOnly = false,
  }) {
    final rows = isar.readingDays
        .where()
        .dayGreaterThan(0)
        .filter()
        .itemTypeEqualTo(to.itemType)
        .optional(ownOnly, (q) => q.ownEqualTo(true))
        .sourceEqualTo(from.source)
        .langEqualTo(from.lang ?? '')
        .group((q) {
          final named = q.nameEqualTo(from.name ?? '');
          final link = from.link ?? '';
          return link.isEmpty ? named : named.or().linkEqualTo(link);
        })
        .findAllSync();
    final now = DateTime.now().millisecondsSinceEpoch;
    isar.readingDays.putAllSync([
      for (final row in rows)
        row
          ..name = to.name ?? ''
          ..source = to.source
          ..link = to.link
          ..lang = to.lang ?? ''
          ..updatedAt = now,
    ]);
  }

  void putSync(ReadingDay row) => isar.readingDays.putSync(row);

  Future<void> add(
    Manga manga, {
    required int seconds,
    int characters = 0,
    int words = 0,
    String? episode,
    bool audio = false,
    DateTime? now,
  }) => dbWriteQueue.run(() {
    final time = now ?? DateTime.now();
    final midnight = DateTime(time.year, time.month, time.day);
    final before = max(0, seconds - time.difference(midnight).inSeconds);
    int early(int of) => before == 0 ? 0 : (of * before / seconds).round();
    void put(DateTime at, int seconds, int characters, int words) {
      final day = ReadingDay.dayOf(at);
      final row =
          isar.readingDays
              .where()
              .dayEqualTo(day)
              .filter()
              .ownEqualTo(true)
              .itemTypeEqualTo(manga.itemType)
              .audioEqualTo(audio)
              .nameEqualTo(manga.name ?? '')
              .sourceEqualTo(manga.source)
              .linkEqualTo(manga.link)
              .findFirstSync() ??
          ReadingDay(
            clientId: generateClientId(),
            day: day,
            itemType: manga.itemType,
            name: manga.name ?? '',
            source: manga.source,
            link: manga.link,
            lang: manga.lang ?? '',
            audio: audio,
            own: true,
          );
      row
        ..seconds += seconds
        ..characters += characters
        ..words += words
        ..updatedAt = time.millisecondsSinceEpoch;
      if (episode != null && !row.episodes.contains(episode)) {
        row.episodes = [...row.episodes, episode];
      }
      isar.readingDays.putSync(row);
    }

    isar.writeTxnSync(() {
      if (before > 0) {
        put(
          midnight.subtract(const Duration(hours: 1)),
          before,
          early(characters),
          early(words),
        );
      }
      put(
        time,
        seconds - before,
        characters - early(characters),
        words - early(words),
      );
    });
  });
}

ReadingDayRepository readingDayRepository = ReadingDayRepository();
