import 'package:go_router/go_router.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/migration/mass_migration_destination_screen.dart';
import 'package:mangayomi/modules/migration/models/mass_migration_models.dart';
import 'package:mangayomi/modules/migration/widgets/mass_migration_widgets.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/utils/language.dart';

Future<void> moveTitles(BuildContext context, List<Manga> titles) =>
    titles.length == 1
    ? context.push('/migrate', extra: titles.first)
    : Navigator.push(
        context,
        createRoute(
          name: massMigrationRoute,
          page: MassMigrationPreviewScreen(
            groups: buildMassMigrationSourceGroups(
              itemType: titles.first.itemType,
              selectedMangas: titles,
            ),
          ),
        ),
      );

class MassMigrationPreviewScreen extends StatefulWidget {
  const MassMigrationPreviewScreen({required this.groups, super.key});

  final List<MassMigrationSourceGroup> groups;

  @override
  State<MassMigrationPreviewScreen> createState() =>
      _MassMigrationPreviewScreenState();
}

class _MassMigrationPreviewScreenState
    extends State<MassMigrationPreviewScreen> {
  late final _titles = widget.groups.titles;

  late final Set<int> _selected = {for (var i = 0; i < _titles.length; i++) i};

  int? _anchor;

  void _toggle(int index) {
    setState(() {
      if (!_selected.remove(index)) _selected.add(index);
      _anchor = index;
    });
  }

  void _selectRange(int index) {
    final anchor = _anchor;
    if (anchor == null) {
      _toggle(index);
      return;
    }
    setState(() {
      final start = anchor < index ? anchor : index;
      final end = anchor < index ? index : anchor;
      for (var i = start; i <= end; i++) {
        _selected.add(i);
      }
      _anchor = index;
    });
  }

  void _set(Iterable<int> indexes, bool on) {
    setState(() {
      on ? _selected.addAll(indexes) : _selected.removeAll(indexes);
      _anchor = null;
    });
  }

  Widget _all(Iterable<int> indexes, {String? of}) {
    final on = indexes.every(_selected.contains);
    final said = on
        ? context.l10n.deselect_all
        : MaterialLocalizations.of(context).selectAllButtonLabel;
    return IconButton(
      tooltip: of == null ? said : '$said · $of',
      onPressed: indexes.isEmpty ? null : () => _set(indexes, !on),
      icon: Icon(on ? Symbols.deselect_rounded : Symbols.select_all_rounded),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final groups = widget.groups;
    var start = 0;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.mass_migration_preview_items),
        actions: [
          _all([for (var i = 0; i < _titles.length; i++) i]),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: CustomScrollView(
              slivers: [
                for (final group in groups)
                  SliverMainAxisGroup(
                    slivers: _group(
                      context,
                      group,
                      (start += group.count) - group.count,
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(ShioriSpace.s16),
              child: SizedBox(
                width: double.infinity,
                child: ShioriButton(
                  expand: true,
                  label: l10n.mass_migration_select_destination_source,
                  onPressed: _selected.isEmpty ? null : _chooseDestination,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _chooseDestination() {
    var i = 0;
    final chosen = [
      for (final group in widget.groups)
        group.withOnly([
          for (final title in group.items)
            if (_selected.contains(i++)) title,
        ]),
    ].where((group) => group.items.isNotEmpty).toList();
    Navigator.push(
      context,
      createRoute(
        name: massMigrationRoute,
        page: MassMigrationDestinationScreen(groups: chosen),
      ),
    );
  }

  List<Widget> _group(
    BuildContext context,
    MassMigrationSourceGroup group,
    int start,
  ) {
    final l10n = context.l10n;
    final indexes = [for (var i = 0; i < group.count; i++) start + i];
    return [
      PinnedHeaderSliver(
        child: Material(
          color: context.shiori.color.ink0,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: MassMigrationSourceIcon(source: group.source),
                title: Text(group.nameIn(l10n)),
                subtitle: Text(
                  [
                    if ((group.lang ?? '').isNotEmpty)
                      languageName(context, group.lang!),
                    l10n.n_selected(indexes.where(_selected.contains).length),
                  ].join(' · '),
                ),
                trailing: widget.groups.length == 1
                    ? null
                    : _all(indexes, of: group.nameIn(l10n)),
              ),
              const Divider(height: 1),
            ],
          ),
        ),
      ),
      SliverList.builder(
        itemCount: group.count,
        itemBuilder: (context, i) => _row(context, group, start + i),
      ),
    ];
  }

  Widget _row(BuildContext context, MassMigrationSourceGroup group, int index) {
    final l10n = context.l10n;
    final manga = _titles[index];
    final selected = _selected.contains(index);
    final by = [
      if ((manga.author ?? '').trim().isNotEmpty) manga.author!,
      if ((manga.artist ?? '').trim().isNotEmpty) manga.artist!,
    ].join(' · ');
    final count = countOfChapters(l10n, group.itemType, manga.chapters.length);
    return Column(
      children: [
        ShioriListRow(
          leading: MassMigrationCover(libraryItem: manga, source: group.source),
          title: manga.name ?? l10n.mass_migration_unknown_title,
          titleMaxLines: 10,
          subtitle: by.isEmpty ? count : by,
          detail: by.isEmpty ? null : count,
          selected: selected,
          onTap: () => _toggle(index),
          onLongPress: () => _selectRange(index),
          onSecondaryTap: () => _selectRange(index),
          trailing: selected
              ? const Padding(
                  padding: EdgeInsets.all(ShioriSpace.s12),
                  child: Icon(Symbols.check_circle_rounded, fill: 1),
                )
              : null,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
          child: MassMigrationChapterSection(
            title: group.itemType == ItemType.anime
                ? l10n.episodes
                : l10n.chapters,
            itemType: group.itemType,
            chapters: [
              for (final chapter in manga.chapters)
                chapter.name ?? l10n.unknown,
            ],
          ),
        ),
      ],
    );
  }
}
