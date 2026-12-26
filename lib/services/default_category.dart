import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/category_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';

int? defaultCategoryId(Settings settings, ItemType itemType) =>
    switch (itemType) {
      ItemType.manga => settings.defaultMangaCategory,
      ItemType.anime => settings.defaultAnimeCategory,
      ItemType.novel => settings.defaultNovelCategory,
    };

void setDefaultCategoryId(Settings settings, ItemType itemType, int? id) {
  switch (itemType) {
    case ItemType.manga:
      settings.defaultMangaCategory = id;
    case ItemType.anime:
      settings.defaultAnimeCategory = id;
    case ItemType.novel:
      settings.defaultNovelCategory = id;
  }
}

List<Category> _categoriesOf(ItemType itemType) => categoryRepository
    .getByItemType(itemType)
    .where((c) => c.id != null)
    .toList();

int? _followed(ItemType itemType, List<Category> categories) {
  final chosen = defaultCategoryId(settingsRepository.current, itemType);
  if (categories.isEmpty || chosen == null) return null;
  return chosen == 0 || categories.any((c) => c.id == chosen) ? chosen : null;
}

void putInLibrary(Manga manga) {
  manga
    ..favorite = true
    ..dateAdded = DateTime.now().millisecondsSinceEpoch;
  final chosen = _followed(manga.itemType, _categoriesOf(manga.itemType));
  if (chosen != null && chosen != 0 && (manga.categories?.isEmpty ?? true)) {
    manga.categories = [chosen];
  }
}

Future<List<Category>?> addToDefaultCategory(Manga manga) async {
  final categories = _categoriesOf(manga.itemType);
  if (_followed(manga.itemType, categories) == null) return null;
  putInLibrary(manga);
  await mangaRepository.save(manga);
  return categories
      .where((c) => manga.categories?.contains(c.id) ?? false)
      .toList();
}
