import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/migration/models/mass_migration_models.dart';
import 'package:mangayomi/modules/migration/widgets/mass_migration_widgets.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/local_books/local_titles.dart';
import 'package:shiori/shiori.dart';

class MassMigrationResolvedItemCard extends StatelessWidget {
  const MassMigrationResolvedItemCard({
    super.key,
    required this.item,
    required this.sourceGroup,
    required this.destinationSource,
    required this.isLoadingCandidate,
    required this.onShouldMigrateChanged,
    required this.onPickAnotherCandidate,
    required this.onSearchByHand,
    this.becomesOneWith,
  });

  final MassMigrationResolvedItem item;
  final MassMigrationSourceGroup sourceGroup;
  final Source destinationSource;
  final bool isLoadingCandidate;
  final ValueChanged<bool> onShouldMigrateChanged;
  final VoidCallback onPickAnotherCandidate;
  final VoidCallback onSearchByHand;

  final Manga? becomesOneWith;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final destination = item.destination ?? destinationSource;
    final destinationChapterNames =
        item.destinationPreview?.chapters
            ?.map((chapter) => chapter.name ?? l10n.unknown)
            .toList() ??
        const <String>[];
    final sourceChapterNames = item.sourceItem.chapters
        .map((chapter) => chapter.name ?? l10n.unknown)
        .toList();

    final arrow = Directionality.of(context) == TextDirection.rtl ? '←' : '→';
    final kind = sourceGroup.itemType;
    final from = countOfChapters(l10n, kind, item.sourceItem.chapters.length);
    final to = countOfChapters(l10n, kind, destinationChapterNames.length);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(ShioriSpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _Side(
                    cover: Row(
                      children: [
                        MassMigrationCover(
                          libraryItem: item.sourceItem,
                          source: sourceGroup.source,
                        ),
                        const SizedBox(width: ShioriSpace.s16),
                        Expanded(
                          child: Icon(
                            Symbols.arrow_forward_rounded,
                            fill: 1,
                            color: context.shiori.color.fgMuted,
                          ),
                        ),
                      ],
                    ),
                    title:
                        item.sourceItem.name ??
                        l10n.mass_migration_unknown_title,
                    sourceName: sourceGroup.nameIn(l10n),
                  ),
                ),
                const SizedBox(width: ShioriSpace.s16),
                Expanded(
                  child: _Side(
                    cover: MassMigrationCover(
                      remoteItem: item.selectedCandidate,
                      source: destination,
                    ),
                    title: item.hasMatch
                        ? (item.selectedCandidate?.name ??
                              l10n.mass_migration_unknown_match)
                        : l10n.mass_migration_no_destination_match,
                    muted: !item.hasMatch,
                    sourceName: destination.name,
                  ),
                ),
              ],
            ),
            const SizedBox(height: ShioriSpace.s12),
            Text(
              [
                '$from $arrow $to',
                if (item.searchResult.usedQuery case final query?
                    when query.isNotEmpty && query != item.sourceItem.name)
                  l10n.mass_migration_query(query),
              ].join(' · '),
              style: context.shiori.caption,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            if ((item.errorMessage ?? '').isNotEmpty) ...[
              const SizedBox(height: ShioriSpace.s8),
              Text(
                item.errorMessage!,
                style: context.shiori.text.meta.copyWith(
                  color: context.shiori.color.error.foreground,
                ),
              ),
            ] else if (item.destinationPreview != null &&
                !item.destinationHasChapters) ...[
              const SizedBox(height: ShioriSpace.s8),
              Text(
                kind == ItemType.anime
                    ? l10n.mass_migration_no_destination_episodes
                    : l10n.mass_migration_no_destination_chapters,
                style: context.shiori.text.meta.copyWith(
                  color: context.shiori.color.error.foreground,
                ),
              ),
            ],
            if (item.canMigrate && item.lost.read > 0) ...[
              const SizedBox(height: ShioriSpace.s8),
              Text(
                l10n.migrate_loses_read(
                  countOfChapters(l10n, kind, item.lost.read),
                ),
                style: context.shiori.text.meta.copyWith(
                  color: context.shiori.color.error.foreground,
                ),
              ),
            ],
            if (becomesOneWith case final other?) ...[
              const SizedBox(height: ShioriSpace.s8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: ShioriSpace.s8,
                children: [
                  Icon(
                    Symbols.merge_rounded,
                    size: context.shiori.scaled(18),
                    color: context.shiori.color.fgMuted,
                  ),
                  Expanded(
                    child: Text(
                      (kind == ItemType.anime
                          ? l10n.mass_migration_becomes_one_episodes
                          : l10n.mass_migration_becomes_one)(
                        other.name ?? l10n.mass_migration_unknown_title,
                        isOwnFiles(other.source)
                            ? l10n.own_files
                            : other.source ?? l10n.unknown,
                      ),
                      style: context.shiori.text.meta.copyWith(
                        color: context.shiori.color.fg,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: ShioriSpace.s12),
            if (item.canMigrate)
              ShioriSegmentedControl<bool>(
                segments: [
                  ShioriSegment(value: false, label: l10n.mass_migration_skip),
                  ShioriSegment(value: true, label: l10n.change),
                ],
                selected: item.shouldMigrate,
                onSelected: onShouldMigrateChanged,
              ),
            if (item.canMigrate) const SizedBox(height: ShioriSpace.s8),
            Wrap(
              spacing: ShioriSpace.s8,
              runSpacing: ShioriSpace.s8,
              children: [
                if (item.searchResult.candidates.length > 1 &&
                    item.destination == null)
                  ShioriButton.secondary(
                    onPressed: isLoadingCandidate
                        ? null
                        : onPickAnotherCandidate,
                    label: isLoadingCandidate
                        ? l10n.mass_migration_loading
                        : l10n.mass_migration_choose_another_result,
                  ),
                ShioriButton.secondary(
                  onPressed: onSearchByHand,
                  label: l10n.search_by_hand,
                ),
              ],
            ),
            const SizedBox(height: ShioriSpace.s8),
            MassMigrationChapterSection(
              title: sourceGroup.nameIn(l10n),
              itemType: kind,
              chapters: sourceChapterNames,
            ),
            MassMigrationChapterSection(
              title: destination.name ?? '',
              itemType: kind,
              chapters: destinationChapterNames,
            ),
          ],
        ),
      ),
    );
  }
}

class _Side extends StatelessWidget {
  const _Side({
    required this.cover,
    required this.title,
    required this.sourceName,
    this.muted = false,
  });

  final Widget cover;
  final String title;
  final String? sourceName;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        cover,
        const SizedBox(height: ShioriSpace.s8),
        Text(
          title,
          style: context.shiori.text.row.copyWith(
            color: muted
                ? context.shiori.color.fgMuted
                : context.shiori.color.fg,
            fontWeight: FontWeight.w600,
          ),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        if ((sourceName ?? '').isNotEmpty)
          Text(
            sourceName!,
            style: context.shiori.caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );
  }
}
