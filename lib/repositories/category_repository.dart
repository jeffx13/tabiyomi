import 'dart:async';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/models/device_local_settings.dart';
import 'package:mangayomi/repositories/changed_part_repository.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/settings_repository.dart';

class CategoryRepository {
  Category? findById(int id) => isar.categorys.getSync(id);

  Stream<List<Category>> watchAll() => isar.categorys.where().live();

  List<Category> getAll() =>
      isar.categorys.filter().idIsNotNull().findAllSync();

  List<Category> getChangedSince(int since) => isar.categorys
      .where()
      .updatedAtGreaterThan(since, include: true)
      .findAllSync();

  Category? getByClientId(int clientId) =>
      isar.categorys.where().clientIdEqualTo(clientId).findFirstSync();

  bool isNotEmptyByItemType(ItemType itemType) => isar.categorys
      .filter()
      .idIsNotNull()
      .and()
      .forItemTypeEqualTo(itemType)
      .isNotEmptySync();

  List<Category> getByItemType(ItemType itemType) =>
      isar.categorys.filter().forItemTypeEqualTo(itemType).findAllSync();

  Stream<List<Category>> watchByItemTypeSimple(ItemType itemType) =>
      isar.categorys.filter().forItemTypeEqualTo(itemType).live();

  Stream<List<Category>> watchByItemType(ItemType itemType) => isar.categorys
      .filter()
      .idIsNotNull()
      .and()
      .forItemTypeEqualTo(itemType)
      .live();

  Future<void> setHidden(Category category, bool hidden) =>
      save(category..hide = hidden);

  Future<void> save(Category category) => dbWriteQueue.run(() {
    isar.writeTxnSync(() {
      category.updatedAt = DateTime.now().millisecondsSinceEpoch;
      isar.categorys.putSync(category);
    });
  });

  Future<void> putAll(List<Category> categories) => dbWriteQueue.run(
    () => isar.writeTxn(() => isar.categorys.putAll(categories)),
  );

  Future<void> remove(Category category) => dbWriteQueue.run(
    () => isar.writeTxnSync(() {
      unassignSync(category.id!);
      deleteSync(category.id!);
      changedPartRepository.recordRemoval(
        ActionType.removeCategory,
        category.id,
        category.clientId,
      );
    }),
  );

  void unassignSync(int categoryId) {
    final items = isar.mangas
        .filter()
        .categoriesElementEqualTo(categoryId)
        .findAllSync();
    for (final manga in items) {
      manga.categories = [...?manga.categories]..remove(categoryId);
    }
    isar.mangas.putAllSync(items);
  }

  Future<void> create(Category category) => dbWriteQueue.run(() {
    isar.writeTxnSync(() {
      isar.categorys.putSync(category);
      isar.categorys.putSync(category..pos = category.id);
      final unplaced = isar.categorys
          .filter()
          .posIsNull()
          .or()
          .posEqualTo(Isar.autoIncrement)
          .findAllSync();
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final c in unplaced) {
        c
          ..pos = c.id
          ..updatedAt = now;
      }
      if (unplaced.isNotEmpty) {
        isar.categorys.putAllSync(unplaced);
      }
    });
  });

  int putSync(Category category) => isar.categorys.putSync(category);

  void deleteSync(int id) {
    isar.categorys.deleteSync(id);
    settingsRepository.forgetSync((s) => s.forgetCategory(id));
  }

  void putAllSync(List<Category> categories) =>
      isar.categorys.putAllSync(categories);

  void clearSync() => isar.categorys.clearSync();
}

final categoryRepository = CategoryRepository();
