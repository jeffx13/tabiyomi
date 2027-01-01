import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/player/anime_player_view.dart';
import 'package:mangayomi/modules/player/mixins/anime_player_session_mixin.dart';
import 'package:mangayomi/modules/player/providers/anime_player_controller_provider.dart';
import 'package:mangayomi/modules/read_aloud/novel_tts_service.dart';
import 'package:mangayomi/modules/read_aloud/read_aloud.dart';
import 'package:mangayomi/modules/read_aloud/speech_part.dart';
import 'package:mangayomi/modules/title/providers/isar_providers.dart';
import 'package:mangayomi/modules/widgets/nav_item.dart';
import 'package:mangayomi/modules/widgets/skip_seconds_icon.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/listening_memory.dart';
import 'package:mangayomi/providers/player_state_provider.dart';
import 'package:mangayomi/providers/tab_bar_style_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/services/book_voice/book_voice.dart';
import 'package:mangayomi/utils/chapter_marks.dart';
import 'package:mangayomi/utils/plays_on.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

typedef Listening = ({
  Chapter row,
  Manga manga,
  PlaysOn? book,
  NovelTtsService? voice,
});

final listeningProvider = Provider.autoDispose<Listening?>((ref) {
  for (final told in [playsOn, playerOpen]) {
    told.addListener(ref.invalidateSelf);
    ref.onDispose(() => told.removeListener(ref.invalidateSelf));
  }
  if (playsOn.value case final book?) {
    final row = book.episode;
    return (row: row, manga: row.manga.value!, book: book, voice: null);
  }
  final read = ref.watch(readAloudProvider);
  if (read != null) {
    return read.open
        ? null
        : (
            row: read.row,
            manga: read.book.manga,
            book: null,
            voice: NovelTtsService.instance,
          );
  }
  final last = ref.watch(listeningMemoryProvider).last;
  if (last == null || playerOpen.value) return null;
  final row = chapterRepository.findByIdSync(last.chapterId);
  row?.manga.loadSync();
  final manga = row?.manga.value;
  if (row == null || manga == null) return null;
  return (row: row, manga: manga, book: null, voice: null);
});

class ListeningBar extends ConsumerWidget {
  const ListeningBar({super.key, this.lowest = false});

  final bool lowest;

  Future<void> _resumeVoice(
    BuildContext context,
    WidgetRef ref,
    Chapter chapter, {
    required bool play,
  }) async {
    final last = ref.read(listeningMemoryProvider).last;
    if (last != null) pendingReadAloud = (heard: last, play: play);
    await pushMangaReaderView(
      context: context,
      chapter: chapter,
      loadsOnPage: true,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = ref.watch(listeningProvider);
    if (shown == null) return const SizedBox.shrink();
    final (:row, :manga, :book, :voice) = shown;
    final ofPlayer = manga.itemType == ItemType.anime;
    void stop() {
      if (ref.read(readAloudProvider) != null) {
        unawaited(NovelTtsService.instance.stop());
      }
      if (voice != null) return;
      book?.end();
      ref.read(listeningMemoryProvider.notifier).keepLast(null);
    }

    ref.listen(getMangaDetailStreamProvider(mangaId: manga.id!), (_, title) {
      if (title case AsyncData(value: null) when book == null) stop();
    });
    return ListenableBuilder(
      listenable: Listenable.merge([book, voice]),
      builder: (context, _) {
        final file = book?.episode ?? row;
        final paragraphs = voice?.paragraphs.length ?? 0;
        final left = ofPlayer && book == null ? _left(row, context.l10n) : null;
        return _Bar(
          manga: manga,
          name:
              book?.part ??
              left?.part ??
              nameOfChapter(file, manga, context.l10n),
          below: book?.notice ?? manga.name ?? '',
          progress: switch ((book, voice)) {
            (final book?, _) => book.progress,
            (_, final voice?) when paragraphs > 0 =>
              (voice.currentIndex + 1) / paragraphs,
            _ => left?.progress,
          },
          playing: book?.playing ?? voice?.state == TtsState.playing,
          loading: book?.loading ?? false,
          lowest: lowest,
          skips: ofPlayer,
          onSkip: book == null || book.loading ? null : book.skipBack,
          onToggle: () {
            if (book != null) return book.toggle();
            if (voice != null) return unawaited(voice.toggle());
            if (ofPlayer) return KeptPlayer.play(row);
            unawaited(_resumeVoice(context, ref, row, play: true));
          },
          onOpen: () => unawaited(switch ((book, voice)) {
            (_?, _) => context.push<void>('/animePlayerView', extra: file.id!),
            (_, null) when !ofPlayer => _resumeVoice(
              context,
              ref,
              row,
              play: false,
            ),
            _ => () {
              AnimePlayerSessionMixin.opensPaused = file.id;
              return pushMangaReaderView(
                context: context,
                chapter: file,
                loadsOnPage: true,
              );
            }(),
          }),
          onStop: stop,
        );
      },
    );
  }
}

({String? part, double? progress}) _left(Chapter file, AppLocalizations l10n) {
  final at = keptPlaceOf(file);
  final length = Duration(milliseconds: int.tryParse(file.duration ?? '') ?? 0);
  final marks = BookVoice.instance.marks(file) ?? const [];
  final index = marks.isEmpty ? null : chapterAt(marks, at);
  final (start, end) = index == null
      ? (Duration.zero, length)
      : chapterSpan(marks, index, length);
  return (
    part: index == null ? null : chapterName(l10n, marks, index),
    progress: end > start
        ? ((at - start).inMilliseconds / (end - start).inMilliseconds).clamp(
            0,
            1,
          )
        : null,
  );
}

class _Bar extends ConsumerWidget {
  const _Bar({
    required this.manga,
    required this.name,
    required this.below,
    required this.progress,
    required this.playing,
    required this.loading,
    required this.lowest,
    required this.skips,
    required this.onSkip,
    required this.onToggle,
    required this.onOpen,
    required this.onStop,
  });

  final Manga manga;

  final String name, below;
  final double? progress;
  final bool playing, loading, lowest;

  final bool skips;

  final VoidCallback? onSkip;
  final VoidCallback onToggle, onOpen, onStop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glass = ref.watch(tabBarStyleProvider) == TabBarStyle.glass;
    final l10n = context.l10n;
    final tokens = context.shiori;
    final c = tokens.color;
    final cover = ClipRRect(
      borderRadius: BorderRadius.circular(ShioriShape.cover),
      child: Image(
        image: resolveCoverImage(manga, ref, line: true),
        width: 28,
        height: 40,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => SizedBox(
          width: 28,
          height: 40,
          child: Icon(Symbols.headphones_rounded, color: c.fgMuted),
        ),
      ),
    );
    final line = LinearProgressIndicator(
      value: progress ?? 0,
      minHeight: 2,
      color: c.accentInk,
      backgroundColor: c.hairline,
    );
    final row = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        glass ? ShioriSpace.s16 : ShioriSpace.s12,
        ShioriSpace.s8,
        ShioriSpace.s4,
        ShioriSpace.s8,
      ),
      child: Row(
        children: [
          cover,
          const SizedBox(width: ShioriSpace.s12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tokens.text.row,
                ),
                Text(
                  below,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: glass
                      ? tokens.caption.copyWith(color: c.fg)
                      : tokens.caption,
                ),
              ],
            ),
          ),
          if (skips)
            Consumer(
              builder: (_, ref, _) {
                final seconds = ref.watch(
                  defaultDoubleTapToSkipLengthStateProvider,
                );
                return IconButton(
                  tooltip: l10n.shortcut_seek_back(seconds),
                  color: c.fg,
                  onPressed: onSkip,
                  icon: SkipSecondsIcon(seconds: seconds, forward: false),
                );
              },
            ),
          IconButton(
            tooltip: playing ? l10n.tts_pause : l10n.tts_play,
            iconSize: 28,
            color: c.fg,
            onPressed: onToggle,
            icon: loading
                ? const SizedBox.square(
                    dimension: 28,
                    child: ShioriLoading.inline(),
                  )
                : Icon(
                    playing
                        ? Symbols.pause_rounded
                        : Symbols.play_arrow_rounded,
                    fill: 1,
                  ),
          ),
          IconButton(
            tooltip: l10n.tts_stop,
            color: c.fg,
            onPressed: onStop,
            icon: const Icon(Symbols.close_rounded),
          ),
        ],
      ),
    );
    final body = InkWell(
      onTap: onOpen,
      child: glass
          ? Stack(
              children: [
                row,
                Positioned(
                  left: ShioriSpace.s32,
                  right: ShioriSpace.s32,
                  bottom: 2,
                  child: line,
                ),
              ],
            )
          : Column(mainAxisSize: MainAxisSize.min, children: [line, row]),
    );
    return MessagesAbove(
      lowest: lowest,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: tabNameMaxScale,
        child: glass
            ? SafeArea(
                top: false,
                bottom: false,
                child: Builder(
                  builder: (context) => Padding(
                    padding: EdgeInsets.fromLTRB(
                      tabCapsuleMargin,
                      lowest ? ShioriSpace.s8 : 0,
                      tabCapsuleMargin,
                      lowest ? tabCapsuleGap(context) : ShioriSpace.s8,
                    ),
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      heightFactor: 1,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: tabCapsuleMaxWidth,
                        ),
                        child: ShioriGlass(
                          radius: ShioriShape.pill,
                          child: Material(
                            type: MaterialType.transparency,
                            child: body,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              )
            : Material(
                color: c.ink1,
                child: SafeArea(top: false, bottom: lowest, child: body),
              ),
      ),
    );
  }
}
