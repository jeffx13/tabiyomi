import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/browse/sourceless/missing_sources.dart';
import 'package:mangayomi/modules/title/providers/isar_providers.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';
import 'package:mangayomi/modules/widgets/locked_row.dart';
import 'package:mangayomi/providers/incognito_mode_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/book_voice/book_voice.dart';
import 'package:mangayomi/services/local_books/audio_title.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/services/reader/chapter_progress.dart';
import 'package:mangayomi/services/reader/next_chapter.dart';
import 'package:mangayomi/services/sourceless_titles.dart';
import 'package:mangayomi/utils/chapter_marks.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

({Chapter chapter, bool again})? namedChapterOf(
  Manga manga,
  Iterable<Chapter> all, {
  required bool incognito,
}) {
  final chapters = withoutTrailers(all);
  if (chapters.isEmpty) return null;
  final resume = resumeTargetFor(manga, incognito: incognito);
  final hidden = settingsRepository.current.hiddenGroupsOf(manga.id);
  if (chapters.every(
        (c) => (c.isRead ?? false) || hidden.contains(c.scanlator),
      ) &&
      (resume == null || isFinished(manga.itemType, resume))) {
    final next = repeatTargetFor(manga, incognito: incognito);
    return next == null
        ? (chapter: manga.chaptersInOrder().first, again: true)
        : (chapter: next, again: false);
  }
  if (resume != null) return (chapter: resume, again: false);
  final next = firstUnreadChapterFor(manga);
  return next == null ||
          (next.isRead ?? false) ||
          !chapters.any((c) => c.isRead ?? false)
      ? null
      : (chapter: next, again: false);
}

class ReadActionButton extends ConsumerWidget {
  const ReadActionButton({super.key, required this.manga});

  final Manga manga;

  String _named(Chapter chapter, AppLocalizations l10n, {required bool again}) {
    final marks = isAudioTitle(manga)
        ? BookVoice.instance.marks(chapter)
        : null;
    if (marks == null || marks.length < 2) {
      return nameOfChapter(chapter, manga, l10n);
    }
    final place = int.tryParse(chapter.lastPageRead ?? '') ?? 0;
    final length = int.tryParse(chapter.duration ?? '') ?? 0;
    final at = again || length > 0 && place >= length - 10000 ? 0 : place;
    return chapterName(
      l10n,
      marks,
      chapterAt(marks, Duration(milliseconds: at)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    // Audiobook chapter marks load after the page
    listenable: BookVoice.instance,
    builder: (context, _) => _build(context, ref),
  );

  Widget _build(BuildContext context, WidgetRef ref) {
    if (manga.id case final id?) ref.watch(historyChangesProvider(mangaId: id));
    final chapters = withoutTrailers(manga.chapters);
    final l10n = context.l10n;
    Widget padded(Widget child) => Padding(
      padding: const EdgeInsets.fromLTRB(
        ShioriSpace.s16,
        ShioriSpace.s8,
        ShioriSpace.s16,
        ShioriSpace.s4,
      ),
      child: child,
    );
    Widget? install;
    if (lacksSource(manga)) {
      final offer = offeredSourceOf(manga);
      if (offer != null) {
        install = InstallSourcesButton(
          sources: [offer],
          label: l10n.install_named(offer.name ?? ''),
          expand: true,
        );
      } else if (manga.favorite ?? false) {
        install = ShioriButton(
          expand: true,
          icon: Symbols.swap_horiz_rounded,
          label: l10n.migrate,
          onPressed: () => context.push('/migrate', extra: manga),
        );
      }
      if (install != null &&
          downloadRepository.getDownloadedIdsAmong([
            for (final chapter in chapters) chapter.id!,
          ]).isEmpty) {
        return padded(install);
      }
    }
    if (chapters.isEmpty) return const SizedBox.shrink();
    ref.watchLocks(manga);
    final incognito = ref.watch(incognitoModeStateProvider);
    final named = namedChapterOf(manga, chapters, incognito: incognito);
    final (start, startAgain) = isAudioTitle(manga)
        ? (l10n.play, l10n.play)
        : manga.itemType == ItemType.anime
        ? (l10n.watch, l10n.watch_again)
        : (l10n.read, l10n.read_again);
    final locked = named?.again ?? false
        ? null
        : lockedNextOf(manga, incognito: incognito);
    final lock = locked == null ? null : ref.watchLockOf(locked);
    final wanted = named?.chapter ?? firstUnreadChapterFor(manga)!;
    final opens = lock != null ? wanted : openableAt(manga, wanted);
    final (name, again) = opens == null || opens.id == wanted.id
        ? (named?.chapter, named?.again ?? false)
        : (opens, opens.isRead ?? false);
    final read = IconTheme.merge(
      data: const IconThemeData(fill: 1),
      child: ShioriButton(
        variant: install == null
            ? ShioriButtonVariant.primary
            : ShioriButtonVariant.secondary,
        expand: true,
        maxLines: 2,
        icon: lock == null ? Symbols.play_arrow_rounded : Symbols.lock_rounded,
        label: lock != null
            ? '${_named(locked!, l10n, again: false)} · '
                  '${lockInWords(l10n, lock)}'
            : name == null
            ? start
            : '${again ? startAgain : l10n.continue_reading} · '
                  '${_named(name, l10n, again: again)}',
        onPressed:
            lock != null ||
                opens == null ||
                ref.watch(isLongPressedStateProvider)
            ? null
            : () => pushMangaReaderView(context: context, chapter: opens),
      ),
    );
    return padded(
      install == null
          ? read
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: ShioriSpace.s8,
              children: [install, read],
            ),
    );
  }
}
