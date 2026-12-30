import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/repositories/chapter_consolidation.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/manga_repository.dart';

class RestoreRepository {
  int done = 0;

  Future<T> run<T>(T Function() body) => dbWriteQueue.run(() {
    final result = isar.writeTxnSync<T>(body);
    done++;
    return result;
  });

  void clearKindsSync(Set<ItemType> kinds) {
    for (final kind in kinds) {
      final titles = isar.mangas
          .filter()
          .itemTypeEqualTo(kind)
          .not()
          .isLocalArchiveEqualTo(true)
          .findAllSync();
      titles.forEach(mangaRepository.tellDeleted);
      final ids = [for (final title in titles) title.id!];
      final chapterIds = [
        for (final id in ids)
          ...isar.chapters
              .where()
              .mangaIdEqualToAnyIsRead(id)
              .idProperty()
              .findAllSync(),
      ];
      isar.downloads.deleteAllSync(chapterIds);
      isar.chapters.deleteAllSync(chapterIds);
      for (final id in ids) {
        isar.historys.where().mangaIdEqualTo(id).deleteAllSync();
        isar.updates.where().mangaIdEqualTo(id).deleteAllSync();
        isar.tracks.where().mangaIdEqualToAnyItemType(id).deleteAllSync();
      }
      isar.mangas.deleteAllSync(ids);

      final gone = isar.categorys
          .filter()
          .forItemTypeEqualTo(kind)
          .idProperty()
          .findAllSync()
          .whereType<int>()
          .toSet();
      isar.categorys.deleteAllSync(gone.toList());
      final kept = isar.mangas
          .filter()
          .itemTypeEqualTo(kind)
          .categoriesIsNotEmpty()
          .findAllSync();
      for (final manga in kept) {
        manga.categories = manga.categories!
            .where((id) => !gone.contains(id))
            .toList();
      }
      isar.mangas.putAllSync(kept);
    }
    clearChapterAliases(isar);
  }
}

final restoreRepository = RestoreRepository();
