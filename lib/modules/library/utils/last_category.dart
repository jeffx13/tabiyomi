import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/library/providers/library_pages.dart';

/// Category ids start at 1
const _withoutCategory = 0;

Object lastLibraryTab(Settings? settings, ItemType kind) =>
    switch (switch (kind) {
      ItemType.manga => settings?.libraryLastCategoryIdMangas,
      ItemType.anime => settings?.libraryLastCategoryIdAnime,
      ItemType.novel => settings?.libraryLastCategoryIdNovel,
    }) {
      null => LibraryTab.all,
      _withoutCategory => LibraryTab.uncategorized,
      final id => id,
    };

void setLastLibraryTab(Settings settings, ItemType kind, Object tab) {
  final id = switch (tab) {
    final int id => id,
    LibraryTab.uncategorized => _withoutCategory,
    _ => null,
  };
  switch (kind) {
    case ItemType.manga:
      settings.libraryLastCategoryIdMangas = id;
    case ItemType.anime:
      settings.libraryLastCategoryIdAnime = id;
    case ItemType.novel:
      settings.libraryLastCategoryIdNovel = id;
  }
}
