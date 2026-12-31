import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/history/history_entry.dart';
import 'package:mangayomi/modules/library/providers/book_progress.dart';
import 'package:mangayomi/modules/library/providers/isar_providers.dart';
import 'package:mangayomi/modules/library/providers/library_settings_provider.dart';
import 'package:mangayomi/modules/main_view/nav_actions.dart';
import 'package:mangayomi/modules/title/chapter_bulk_actions.dart';
import 'package:mangayomi/modules/widgets/text_lines_height.dart';
import 'package:mangayomi/modules/widgets/whole_text.dart';
import 'package:mangayomi/providers/category_providers.dart';
import 'package:mangayomi/providers/chapter_downloads_provider.dart';
import 'package:mangayomi/providers/downloaded_only_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/settings_invalidation.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/local_books/folder_rules.dart';
import 'package:mangayomi/services/local_books/removed_folders.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/services/reader/chapter_progress.dart';
import 'package:mangayomi/services/reader/next_chapter.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/services/local_books/audio_title.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/item_type_filters.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class ContinueShelfState extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.showContinueShelf ?? true;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.showContinueShelf = value);
  }
}

final continueShelfProvider = NotifierProvider<ContinueShelfState, bool>(
  ContinueShelfState.new,
);

class ContinueEntry {
  const ContinueEntry({
    required this.manga,
    required this.chapter,
    required this.progress,
  });

  final Manga manga;
  final Chapter chapter;

  final double progress;
}

List<ContinueEntry> continueEntries(
  List<History> history, {
  required List<Chapter?> Function(List<int> ids) chaptersByIds,
  required List<Manga?> Function(List<int> ids) mangaByIds,
  Chapter Function(Manga manga, History last, Chapter chapter)? pickUp,
  double Function(Manga manga)? progressOf,
  bool Function(Manga manga, Chapter chapter)? opens,
  bool Function(Manga manga)? listed,
  Set<String> removedFolders = const {},
  int limit = 12,
  int batch = 24,
}) {
  final seen = <int>{};
  final out = <ContinueEntry>[];
  for (final rows in history.slices(batch)) {
    final chapterById = {
      for (final c in chaptersByIds([
        for (final h in rows) ?h.chapterId,
      ]).nonNulls)
        c.id: c,
    };
    final mangaById = {
      for (final m in mangaByIds([
        for (final c in chapterById.values) ?c.mangaId,
      ]).nonNulls)
        m.id: m,
    };
    for (final h in rows) {
      final last = chapterById[h.chapterId];
      final manga = mangaById[last?.mangaId];
      if (last == null || manga == null) continue;
      if (!(manga.favorite ?? false) || !seen.add(manga.id!)) continue;
      if (h.offContinue ?? false) continue;
      if (!(listed?.call(manga) ?? true)) continue;
      if ((manga.isLocalArchive ?? false) &&
          inRemovedFolder(manga.link, removedFolders)) {
        continue;
      }
      final chapter = pickUp?.call(manga, h, last) ?? last;
      final again = (h.again ?? false) && chapter.id != last.id;
      if (isFinished(manga.itemType, chapter) && !again) continue;
      if (!(opens?.call(manga, chapter) ?? true)) continue;
      out.add(
        ContinueEntry(
          manga: manga,
          chapter: chapter,
          progress: progressOf?.call(manga) ?? 0,
        ),
      );
      if (out.length == limit) return out;
    }
  }
  return out;
}

final _continueEntriesProvider = Provider.autoDispose
    .family<List<ContinueEntry>, ItemType>((ref, itemType) {
      final changes = [
        historyRepository
            .watchKind(itemType)
            .listen((_) => ref.invalidateSelf()),
        chapterRepository.watchReadChanges().listen(
          (_) => ref.invalidateSelf(),
        ),
      ];
      ref.onDispose(() {
        for (final change in changes) {
          change.cancel();
        }
      });
      ref.watch(
        getAllMangaStreamProvider(categoryId: null, itemType: itemType),
      );
      final categories =
          ref
              .watch(getMangaCategorieStreamProvider(itemType: itemType))
              .value ??
          const <Category>[];
      ref.watch(
        getSettingsStreamProvider.select(
          (settings) => settings.value?.updatedAt,
        ),
      );
      ref.watch(chapterFiltersProvider);
      final onDevice = ref.watch(downloadedOnlyStateProvider)
          ? ref.watch(downloadedChapterIdsProvider).value ?? const <int>{}
          : null;
      final titlesOnDevice = onDevice == null
          ? null
          : chapterRepository.titlesOf(onDevice);
      final pickUps = ref.watch(pickUpsProvider);
      final removed = ref.watch(removedLocalFoldersProvider);
      return continueEntries(
        historyRepository.newestByItemType(itemType),
        chaptersByIds: chapterRepository.getAllByIds,
        mangaByIds: mangaRepository.getAllByIds,
        pickUp: (manga, history, last) =>
            !(history.again ?? false) &&
                    manga.unreadChaptersCount(settingsRepository.current) ==
                        0 ||
                !(manga.isLocalArchive ?? false) &&
                    !(titlesOnDevice?.contains(manga.id) ?? true)
            ? last
            : pickUps.after(manga, last),
        progressOf: _progress,
        listed: (manga) => shownInLibrary([manga], categories).isNotEmpty,
        opens: (manga, chapter) =>
            onDevice == null ||
            (manga.isLocalArchive ?? false) ||
            onDevice.contains(chapter.id),
        removedFolders: removed,
      );
    });

final repeatedTitlesProvider = Provider.autoDispose<Set<int>>((ref) {
  final changes = [
    historyRepository.watchRepeated().listen((_) => ref.invalidateSelf()),
    chapterRepository.watchReadChanges().listen((_) => ref.invalidateSelf()),
  ];
  ref.onDispose(() {
    for (final change in changes) {
      change.cancel();
    }
  });
  final pickUps = ref.watch(pickUpsProvider);
  return {
    for (final manga in mangaRepository.getAllByIds(
      historyRepository.repeatedIds(),
    ))
      if (manga != null &&
          repeatTargetFor(manga, incognito: false, after: pickUps.after) !=
              null)
        manga.id!,
  };
});

double _progress(Manga manga) {
  if (isBookTitle(manga)) return (bookPercentRead(manga.chapters) ?? 0) / 100;
  return manga.shareRead(settingsRepository.current);
}

class ContinueShelf extends ConsumerWidget {
  const ContinueShelf({super.key, required this.itemType});

  final ItemType itemType;

  static const _coverWidth = 46.0;
  static const _coverHeight = 66.0;
  static const _wordsWidth = 150.0;

  static const _episodeWordsWidth = 172.0;

  static const _lineHeight = 3.0;

  static const _leastPage = 500.0;

  static double heightOf(BuildContext context) {
    final text = context.shiori.text;
    final card = textLinesHeight(context, text.card, 1);
    final meta = textLinesHeight(context, text.meta, 1);
    return math.max(
      _coverHeight,
      card + math.max(card, meta) + meta + ShioriSpace.s4 + _lineHeight,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (MediaQuery.sizeOf(context).height < _leastPage) {
      return const SizedBox.shrink();
    }
    if (!ref.watch(continueShelfProvider)) return const SizedBox.shrink();
    final entries = ref.watch(_continueEntriesProvider(itemType));
    if (entries.isEmpty) return const SizedBox.shrink();

    final height = heightOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    final words = math.min(
      (itemType == ItemType.anime ? _episodeWordsWidth : _wordsWidth) * scale,
      MediaQuery.sizeOf(context).width -
          _coverWidth -
          ShioriSpace.s48 -
          ShioriSpace.s32,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ShioriSectionHeader(
          overline: true,
          title: context.l10n.continue_reading,
          padding: const EdgeInsetsDirectional.fromSTEB(
            ShioriSpace.s16,
            ShioriSpace.s4,
            ShioriSpace.s8,
            ShioriSpace.s4,
          ),
          actionLabel: context.l10n.see_all,
          onAction: () => openHistory(context, itemType),
        ),
        SizedBox(
          height: height + ShioriSpace.s8,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: ShioriSpace.s16,
              vertical: ShioriSpace.s4,
            ),
            itemCount: entries.length,
            separatorBuilder: (_, _) => const SizedBox(width: ShioriSpace.s12),
            itemBuilder: (context, i) => SizedBox(
              width: _coverWidth + ShioriSpace.s12 + words,
              child: _ContinueTile(
                entries[i],
                itemType: itemType,
                words: words,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ContinueTile extends ConsumerWidget {
  const _ContinueTile(
    this.entry, {
    required this.itemType,
    required this.words,
  });

  final ContinueEntry entry;
  final ItemType itemType;

  final double words;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.shiori;
    final c = tokens.color;
    final quiet = tokens.text.meta.copyWith(color: c.fgMuted);
    final manga = entry.manga;
    final chapter = entry.chapter;
    final l10n = context.l10n;
    final height = ContinueShelf.heightOf(context);
    final left = itemType == ItemType.anime
        ? historyProgress(itemType, chapter, l10n)
        : null;
    void menu() => _showMenu(context, manga, chapter);
    return MergeSemantics(
      child: InkWell(
        borderRadius: BorderRadius.circular(ShioriShape.cover),
        onTap: () => pushMangaReaderView(context: context, chapter: chapter),
        onLongPress: menu,
        onSecondaryTap: menu,
        child: Row(
          spacing: ShioriSpace.s12,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(ShioriShape.cover),
              child: ColoredBox(
                color: c.ink2,
                child: RetriedCover(
                  resolveCoverImage(manga, ref),
                  width: ContinueShelf._coverWidth,
                  height: ContinueShelf._coverHeight,
                  excludeFromSemantics: true,
                ),
              ),
            ),
            Expanded(
              child: SizedBox(
                height: height,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    WholeText.name(
                      manga.name ?? '',
                      width: words,
                      maxLines: left == null ? 2 : 1,
                      style: tokens.text.card.copyWith(color: c.fg),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final line in [
                          nameOfChapter(chapter, manga, l10n),
                          ?left,
                        ])
                          Text(
                            line,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: quiet,
                          ),
                        const SizedBox(height: ShioriSpace.s4),
                        ExcludeSemantics(
                          child: ShioriProgressBar(
                            value: entry.progress,
                            height: ContinueShelf._lineHeight,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showMenu(BuildContext context, Manga manga, Chapter chapter) {
  final l10n = context.l10n;
  final container = ProviderScope.containerOf(context, listen: false);
  return showShioriSheet<void>(
    context,
    title: manga.name,
    builder: (sheet) {
      Widget action(
        IconData icon,
        String label,
        VoidCallback run, {
        bool autofocus = false,
      }) => ShioriSettingRow(
        autofocus: autofocus && isTv,
        icon: icon,
        title: label,
        onTap: () {
          Navigator.pop(sheet);
          run();
        },
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          action(
            Symbols.do_not_disturb_on_rounded,
            l10n.remove_from_continue,
            () => _removeFromContinue(l10n, manga),
            autofocus: true,
          ),
          action(
            Symbols.done_all_rounded,
            manga.itemType.markNamed(
              l10n,
              nameOfChapter(chapter, manga, l10n),
              heard: isAudioTitle(manga),
            ),
            () => markWithUndo(
              container,
              chapterRepository.getAllByIds([chapter.id!]).nonNulls,
              read: true,
              said: (l10n) => manga.itemType.markedAs(
                l10n,
                read: true,
                heard: isAudioTitle(manga),
              ),
            ),
          ),
          action(
            Symbols.info_rounded,
            l10n.title_page,
            () => context.push('/manga-reader/detail', extra: manga.id),
          ),
        ],
      );
    },
  );
}

Future<void> _removeFromContinue(AppLocalizations l10n, Manga manga) async {
  await historyRepository.setOffContinue(manga.id!, true);
  botToast(
    l10n.removed_from_continue,
    second: 10,
    tone: ShioriToastTone.success,
    actions: [
      ShioriToastAction(
        l10n.undo,
        () => historyRepository.setOffContinue(manga.id!, false),
      ),
    ],
  );
}
