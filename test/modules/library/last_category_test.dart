import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/library/providers/library_pages.dart';
import 'package:mangayomi/modules/library/utils/last_category.dart';

void main() {
  test('each library remembers its own tab', () {
    final settings = Settings();
    setLastLibraryTab(settings, ItemType.manga, 7);
    setLastLibraryTab(settings, ItemType.anime, LibraryTab.uncategorized);

    expect(lastLibraryTab(settings, ItemType.manga), 7);
    expect(lastLibraryTab(settings, ItemType.anime), LibraryTab.uncategorized);
    expect(lastLibraryTab(settings, ItemType.novel), LibraryTab.all);

    setLastLibraryTab(settings, ItemType.manga, LibraryTab.all);
    expect(lastLibraryTab(settings, ItemType.manga), LibraryTab.all);
  });
}
