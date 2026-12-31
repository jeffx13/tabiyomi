import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/providers/isar_providers.dart';
import 'package:mangayomi/modules/library/providers/library_pages.dart';
import 'package:mangayomi/modules/library/widgets/pick_titles.dart';
import 'package:mangayomi/modules/more/categories/widgets/custom_textfield.dart';
import 'package:mangayomi/providers/category_providers.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/category_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

String tabName(AppLocalizations l10n, Object tab, Category? category) =>
    category?.name ??
    (tab == LibraryTab.uncategorized ? l10n.no_category : l10n.all);

String? updatingTab(AppLocalizations l10n, WidgetRef ref, LibraryPage page) =>
    switch (page.tab) {
      LibraryTab.uncategorized => l10n.updating_without_category,
      final int id => switch (_categoryOf(ref, page.kind, id)?.name) {
        final name? => l10n.updating_name(name),
        null => null,
      },
      _ => null,
    };

Category? _categoryOf(WidgetRef ref, ItemType kind, int id) => ref
    .read(getMangaCategorieStreamProvider(itemType: kind))
    .value
    ?.where((category) => category.id == id)
    .firstOrNull;

Future<void> addTitlesToCategory(
  BuildContext context,
  WidgetRef ref,
  ItemType kind,
  int id,
) async {
  final category = _categoryOf(ref, kind, id);
  final all = libraryCategoryMangaProvider(
    itemType: kind,
    categoryId: null,
    withoutCategories: false,
  );
  if (category == null) return;
  final picked = await showShioriSheet<Set<int>>(
    context,
    title: context.l10n.add_titles_to(category.name ?? ''),
    scrollable: false,
    builder: (_) => PickTitles(
      titles: (ref.read(all).value ?? const []).sortedBy(
        (manga) => (manga.name ?? '').toLowerCase(),
      ),
    ),
  );
  if (picked == null || picked.isEmpty) return;
  final now = DateTime.now().millisecondsSinceEpoch;
  await mangaRepository.putAll([
    for (final manga in mangaRepository.getAllByIds([...picked]).nonNulls)
      manga
        ..categories = [...?manga.categories, id]
        ..updatedAt = now,
  ]);
}

Future<void> showCategorySheet(
  BuildContext context, {
  required ItemType itemType,
  required String title,
  required Category? category,
  required VoidCallback onHide,
}) {
  final l10n = context.l10n;
  return showShioriSheet<void>(
    context,
    title: title,
    builder: (sheet) => StatefulBuilder(
      builder: (_, setState) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (category != null) ...[
            ShioriSettingRow(
              icon: Symbols.edit_rounded,
              title: l10n.rename,
              onTap: () {
                Navigator.pop(sheet);
                renameCategory(context, category);
              },
            ),
            ShioriSwitchRow(
              icon: Symbols.update_rounded,
              title: l10n.update_these_titles,
              value: category.shouldUpdate ?? true,
              onChanged: (on) {
                setState(() => category.shouldUpdate = on);
                categoryRepository.save(category);
              },
            ),
            ShioriSwitchRow(
              icon: Symbols.visibility_rounded,
              title: l10n.show_in_the_library,
              value: true,
              onChanged: (_) {
                Navigator.pop(sheet);
                onHide();
              },
            ),
          ],
          ShioriSettingRow(
            icon: Symbols.reorder_rounded,
            title: l10n.all_categories,
            subtitle: l10n.all_categories_hint,
            arrow: true,
            onTap: () {
              Navigator.pop(sheet);
              context.push('/categories', extra: (true, itemType.index));
            },
          ),
        ],
      ),
    ),
  );
}

Future<void> renameCategory(BuildContext context, Category category) async {
  final name = await promptCategoryName(
    context,
    title: context.l10n.rename_category,
    confirmLabel: context.l10n.rename,
    existing: categoryRepository.getByItemType(category.forItemType),
    initial: category.name,
  );
  if (name == null) return;
  await categoryRepository.save(category..name = name);
}

Future<void> addCategory(BuildContext context, ItemType itemType) async {
  final name = await promptCategoryName(
    context,
    title: context.l10n.add_category,
    confirmLabel: context.l10n.add,
    existing: categoryRepository.getByItemType(itemType),
  );
  if (name == null) return;
  await categoryRepository.create(
    Category(
      forItemType: itemType,
      name: name,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    ),
  );
}
