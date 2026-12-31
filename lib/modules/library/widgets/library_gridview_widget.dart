import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/library/providers/library_state_provider.dart';
import 'package:mangayomi/modules/library/widgets/continue_reader_button.dart';
import 'package:mangayomi/modules/library/widgets/library_entry_utils.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';
import 'package:mangayomi/modules/widgets/bottom_text_widget.dart';
import 'package:mangayomi/modules/widgets/cover_hero.dart';
import 'package:mangayomi/modules/widgets/cover_view_widget.dart';
import 'package:mangayomi/modules/widgets/entry_badge_chip.dart';
import 'package:mangayomi/modules/widgets/cover_grid_layout.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class LibraryGridViewWidget extends ConsumerWidget {
  final bool isCoverOnlyGrid;
  final bool isComfortableGrid;
  final Set<int> mangaIdsList;
  final List<Manga> entriesManga;
  final bool language;
  final bool sourceBadge;
  final bool downloadedChapter;
  final bool continueReaderBtn;
  final bool localSource;
  final ItemType itemType;
  final Settings settings;
  const LibraryGridViewWidget({
    super.key,
    required this.entriesManga,
    required this.isCoverOnlyGrid,
    this.isComfortableGrid = false,
    required this.language,
    this.sourceBadge = false,
    required this.downloadedChapter,
    required this.continueReaderBtn,
    required this.mangaIdsList,
    required this.localSource,
    required this.itemType,
    required this.settings,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = coverGridLayout(
      context,
      columns: ref.watch(libraryGridSizeStateProvider(itemType: itemType)),
      named: isComfortableGrid,
    );
    return SliverPadding(
      padding: layout.room,
      sliver: SliverGrid.builder(
        gridDelegate: layout.delegate,
        itemCount: entriesManga.length,
        itemBuilder: (context, index) {
          final entry = entriesManga[index];
          return Consumer(
            builder: (context, ref, child) {
              final compact = !isComfortableGrid && !isCoverOnlyGrid;
              final unread = entry.unreadChaptersCount(settings);
              final buttonOnTop = compact && continueReaderBtn && unread > 0;
              final percent = percentInto(entry);
              final line = percent == null ? 0.0 : BookLine.height;
              return CoverFlight(
                mangaId: entry.id,
                image: resolveCoverImage(entry, ref),
                onTv: true,
                builder: (context, fly, leaving) => CoverViewWidget(
                  autofocus: isTv && index == 0,
                  tight: !isTv,
                  fly: fly,
                  label: compact ? null : entry.name,
                  isLongPressed: mangaIdsList.contains(entry.id),
                  isComfortableGrid: isComfortableGrid,
                  bottomTextWidget: BottomTextWidget(
                    maxLines: isTv ? 1 : 2,
                    text: entry.name!,
                    isComfortableGrid: isComfortableGrid,
                    tight: !isTv,
                  ),
                  image: resolveCoverImage(entry, ref),
                  onTap: () {
                    leaving();
                    onTapEntry(
                      isLongPressed: ref.read(isLongPressedStateProvider),
                      ref: ref,
                      context: context,
                      entry: entry,
                    );
                  },
                  onLongPress: () => handleLongOrSecondaryTap(
                    ref.read(isLongPressedStateProvider),
                    ref,
                    entry,
                  ),
                  onSecondaryTap: () => handleLongOrSecondaryTap(
                    ref.read(isLongPressedStateProvider),
                    ref,
                    entry,
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(ShioriSpace.s4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 2,
                              children: [
                                LibraryBadgeWidget(
                                  entry: entry,
                                  showLocal: localSource,
                                  unread: unread,
                                ),
                                if (sourceBadge &&
                                    (entry.source ?? '').isNotEmpty)
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 96,
                                    ),
                                    child: EntryBadgeChip(label: entry.source!),
                                  ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.only(
                              top: buttonOnTop
                                  ? context.shiori.scaled(32) + ShioriSpace.s4
                                  : 0,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              spacing: 2,
                              children: [
                                if (downloadedChapter)
                                  DownloadedBadge(
                                    entry: entry,
                                    tone: EntryBadgeChip.onPicture,
                                  ),
                                if (language &&
                                    (entry.lang?.isNotEmpty ?? false))
                                  EntryBadgeChip(
                                    label: entry.lang!.toUpperCase(),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    if (!isComfortableGrid && !isCoverOnlyGrid)
                      BottomTextWidget(
                        text: entry.name!,
                        tight: !isTv,
                        under: line,
                      ),
                    if (percent != null)
                      Positioned(
                        left: ShioriSpace.s4,
                        right: ShioriSpace.s4,
                        bottom: ShioriSpace.s4,
                        child: BookLine(percent),
                      ),

                    if (continueReaderBtn)
                      PositionedDirectional(
                        top: compact
                            ? ContinueReaderButton.insetOf(context)
                            : null,
                        bottom: compact
                            ? null
                            : ContinueReaderButton.insetOf(context) + line,
                        end: ContinueReaderButton.insetOf(context),
                        child: ContinueReaderButton(
                          entry: entry,
                          unread: unread,
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
