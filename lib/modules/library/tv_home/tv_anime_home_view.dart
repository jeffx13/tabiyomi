import 'package:mangayomi/modules/library/providers/library_pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/modules/history/providers/isar_providers.dart';
import 'package:mangayomi/modules/library/providers/isar_providers.dart';
import 'package:mangayomi/utils/item_type_filters.dart';
import 'package:mangayomi/modules/main_view/providers/tv_mode_provider.dart';
import 'package:mangayomi/providers/category_providers.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/modules/library/tv_home/widgets/tv_home_top_bar.dart';
import 'package:mangayomi/modules/library/tv_home/widgets/tv_home_hero.dart';
import 'package:mangayomi/modules/library/tv_home/widgets/tv_home_row.dart';
import 'package:mangayomi/modules/library/tv_home/widgets/tv_category_pills.dart';
import 'package:mangayomi/modules/library/tv_home/widgets/tv_empty_home.dart';

class TvAnimeHomeView extends ConsumerStatefulWidget {
  const TvAnimeHomeView({super.key, required this.settings});

  final Settings settings;

  @override
  ConsumerState<TvAnimeHomeView> createState() => _TvAnimeHomeViewState();
}

class _TvAnimeHomeViewState extends ConsumerState<TvAnimeHomeView> {
  final _searchController = TextEditingController();
  String _query = '';
  int? _selected;

  final _scopeTopbar = FocusScopeNode(debugLabel: 'tvHomeTopbar');
  final _scopePills = FocusScopeNode(debugLabel: 'tvHomePills');
  final _scopeHero = FocusScopeNode(debugLabel: 'tvHomeHero');
  final _scopeRows = List.generate(
    12,
    (i) => FocusScopeNode(debugLabel: 'tvHomeRow$i'),
  );
  final _scopeGrid = FocusScopeNode(debugLabel: 'tvHomeGrid');
  List<FocusScopeNode> _order = const [];

  @override
  void dispose() {
    _searchController.dispose();
    _scopeTopbar.dispose();
    _scopePills.dispose();
    _scopeHero.dispose();
    _scopeGrid.dispose();
    for (final s in _scopeRows) {
      s.dispose();
    }
    super.dispose();
  }

  KeyEventResult _handleVertical(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final k = event.logicalKey;
    if (k != LogicalKeyboardKey.arrowDown && k != LogicalKeyboardKey.arrowUp) {
      return KeyEventResult.ignored;
    }
    final cur = _order.indexWhere((s) => s.hasFocus);
    if (cur == -1) return KeyEventResult.ignored;
    final down = k == LogicalKeyboardKey.arrowDown;

    if (identical(_order[cur], _scopeGrid)) {
      final moved =
          FocusManager.instance.primaryFocus?.focusInDirection(
            down ? TraversalDirection.down : TraversalDirection.up,
          ) ??
          false;
      if (moved) return KeyEventResult.handled;
    }

    final target = down ? cur + 1 : cur - 1;
    if (target < 0 || target >= _order.length) return KeyEventResult.ignored;
    final curDesc = _order[cur].traversalDescendants.toList();
    final col = curDesc.indexWhere((n) => n.hasPrimaryFocus);
    _focusSection(_order[target], col < 0 ? 0 : col);
    return KeyEventResult.handled;
  }

  bool _focusSection(FocusScopeNode scope, int column) {
    final descendants = scope.traversalDescendants.toList();
    if (descendants.isEmpty) return false;
    descendants[column.clamp(0, descendants.length - 1)].requestFocus();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final animeAsync = ref.watch(
      getAllMangaStreamProvider(categoryId: null, itemType: ItemType.anime),
    );
    final catsAsync = ref.watch(
      getMangaCategorieStreamProvider(itemType: ItemType.anime),
    );

    final allAnime =
        animeAsync.asData?.value ??
        mangaRepository.getFavoritesByItemType(ItemType.anime);
    return Scaffold(
      body: Builder(
        builder: (context) {
          final allCats = catsAsync.asData?.value ?? const <Category>[];
          final hiddenCats = allCats.where((c) => c.hide ?? false).toList()
            ..sort((a, b) => (a.pos ?? 0).compareTo(b.pos ?? 0));
          final cats = allCats.where((c) => !(c.hide ?? false)).toList()
            ..sort((a, b) => (a.pos ?? 0).compareTo(b.pos ?? 0));
          final visible =
              ref
                  .watch(
                    libraryCategoryMangaProvider(
                      itemType: ItemType.anime,
                      categoryId: null,
                      withoutCategories: false,
                    ),
                  )
                  .value ??
              shownInLibrary(allAnime, allCats);

          if (allAnime.isEmpty) return const TvEmptyHome();

          final settings = widget.settings;
          final entries =
              ref
                  .watch(
                    libraryPageProvider((
                      kind: ItemType.anime,
                      tab: LibraryTab.all,
                      query: _query.trim(),
                      ignoreFilters: false,
                    )),
                  )
                  .value ??
              const <Manga>[];

          final historyIds =
              (ref
                          .watch(
                            getAllHistoryStreamProvider(
                              itemType: ItemType.anime,
                            ),
                          )
                          .asData
                          ?.value ??
                      const <History>[])
                  .where((h) => !(h.offContinue ?? false))
                  .map((h) => h.mangaId)
                  .whereType<int>()
                  .toSet();
          final updatedIds =
              (ref
                          .watch(
                            getAllUpdateStreamProvider(
                              itemType: ItemType.anime,
                            ),
                          )
                          .asData
                          ?.value ??
                      const <Update>[])
                  .map((u) => u.mangaId)
                  .whereType<int>()
                  .toSet();

          final continueList =
              entries.where((m) => historyIds.contains(m.id)).toList()
                ..sort((a, b) => (b.lastRead ?? 0).compareTo(a.lastRead ?? 0));
          final unread = updatedIds.isEmpty
              ? const <int, int>{}
              : chapterRepository.unreadByTitle();
          final newEpisodes =
              entries
                  .where(
                    (m) =>
                        updatedIds.contains(m.id) && unread.containsKey(m.id),
                  )
                  .toList()
                ..sort(
                  (a, b) => (b.lastUpdate ?? 0).compareTo(a.lastUpdate ?? 0),
                );
          final recent = [...entries]
            ..sort((a, b) => (b.dateAdded ?? 0).compareTo(a.dateAdded ?? 0));
          final heroItems = (continueList.isNotEmpty ? continueList : recent)
              .take(6)
              .toList();

          final selectedId =
              (_selected != null && cats.any((c) => c.id == _selected))
              ? _selected
              : null;

          final q = _query.trim().toLowerCase();
          final searching = q.isNotEmpty;

          final order = <FocusScopeNode>[_scopeTopbar, _scopePills];
          Widget content;
          if (visible.isEmpty) {
            content = Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  context.l10n.tv_hidden_categories(context.l10n.all),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.shiori.color.fgMuted),
                ),
              ),
            );
          } else if (searching) {
            final catName = selectedId == null
                ? null
                : cats
                      .firstWhere(
                        (c) => c.id == selectedId,
                        orElse: () => cats.first,
                      )
                      .name;
            final matches = selectedId == null
                ? entries
                : entries
                      .where(
                        (m) => (m.categories ?? const <int>[]).contains(
                          selectedId,
                        ),
                      )
                      .toList();
            order.add(_scopeGrid);
            content = FocusScope(
              node: _scopeGrid,
              child: TvMangaGrid(
                items: matches,
                emptyLabel: catName == null
                    ? context.l10n.tv_no_match
                    : context.l10n.tv_no_match_in(catName),
              ),
            );
          } else if (entries.isEmpty) {
            content = Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  context.l10n.tv_filters_match_none,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.shiori.color.fgMuted),
                ),
              ),
            );
          } else if (selectedId == null) {
            order.add(_scopeHero);
            final rows = <Widget>[
              FocusScope(
                node: _scopeHero,
                child: TvHomeHero(items: heroItems),
              ),
            ];
            var ri = 0;
            void addRow(String title, List<Manga> items) {
              if (ri >= _scopeRows.length) return;
              final scope = _scopeRows[ri++];
              order.add(scope);
              rows.add(
                FocusScope(
                  node: scope,
                  child: TvHomeRow(title: title, items: items),
                ),
              );
            }

            if (continueList.isNotEmpty) {
              addRow(context.l10n.continue_watching, continueList);
            }
            if (newEpisodes.isNotEmpty) {
              addRow(context.l10n.new_episodes_title, newEpisodes);
            }
            addRow(context.l10n.recently_added, recent);

            if (ref.watch(tvHomeGenreRowsProvider)) {
              final byGenre = <String, List<Manga>>{};
              for (final m in entries) {
                for (final g in (m.genre ?? const <String>[])) {
                  final t = g.trim();
                  if (t.isNotEmpty) (byGenre[t] ??= <Manga>[]).add(m);
                }
              }
              final genreRows =
                  byGenre.entries.where((e) => e.value.length >= 3).toList()
                    ..sort((a, b) => b.value.length.compareTo(a.value.length));
              for (final g in genreRows.take(6)) {
                addRow(g.key, g.value);
              }
            }
            content = ListView(
              padding: const EdgeInsets.only(bottom: 28),
              children: rows,
            );
          } else {
            final catName = cats
                .firstWhere((c) => c.id == selectedId, orElse: () => cats.first)
                .name;
            final inCat = entries
                .where(
                  (m) => (m.categories ?? const <int>[]).contains(selectedId),
                )
                .toList();
            final catContinue =
                inCat.where((m) => historyIds.contains(m.id)).toList()..sort(
                  (a, b) => (b.lastRead ?? 0).compareTo(a.lastRead ?? 0),
                );
            final catRecent = [...inCat]
              ..sort((a, b) => (b.dateAdded ?? 0).compareTo(a.dateAdded ?? 0));
            final catHero = (catContinue.isNotEmpty ? catContinue : catRecent)
                .take(6)
                .toList();

            if (inCat.isEmpty) {
              order.add(_scopeGrid);
              content = FocusScope(
                node: _scopeGrid,
                child: TvMangaGrid(
                  items: inCat,
                  emptyLabel: context.l10n.tv_category_empty,
                ),
              );
            } else {
              // FocusScope can't wrap a sliver
              order.add(_scopeHero);
              if (catContinue.isNotEmpty) order.add(_scopeRows[0]);
              order.add(_scopeGrid);
              content = NestedScrollView(
                headerSliverBuilder: (context, _) => [
                  SliverToBoxAdapter(
                    child: FocusScope(
                      node: _scopeHero,
                      child: TvHomeHero(items: catHero),
                    ),
                  ),
                  if (catContinue.isNotEmpty)
                    SliverToBoxAdapter(
                      child: FocusScope(
                        node: _scopeRows[0],
                        child: TvHomeRow(
                          title: context.l10n.continue_watching,
                          items: catContinue,
                        ),
                      ),
                    ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(22, 16, 22, 8),
                      child: Text(
                        catName ?? '',
                        style: TextStyle(
                          fontSize: ShioriType.reference.section.fontSize,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
                body: FocusScope(
                  node: _scopeGrid,
                  child: TvMangaGrid(items: inCat),
                ),
              );
            }
          }
          _order = order;

          final pageBg = context.shiori.color.ink0;
          return Focus(
            onKeyEvent: _handleVertical,
            child: Column(
              children: [
                FocusScope(
                  node: _scopeTopbar,
                  child: TvHomeTopBar(
                    controller: _searchController,
                    settings: settings,
                    entries: visible,
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                FocusScope(
                  node: _scopePills,
                  child: TvCategoryPills(
                    selected: selectedId,
                    categories: cats,
                    hidden: hiddenCats,
                    onSelect: (id) => setState(() => _selected = id),
                  ),
                ),
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(child: content),
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 36,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [pageBg, pageBg.withValues(alpha: 0)],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
