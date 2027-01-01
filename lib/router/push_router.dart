import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/player/mixins/anime_player_session_mixin.dart';
import 'package:mangayomi/modules/player/player_session.dart';
import 'package:mangayomi/modules/player/providers/anime_player_controller_provider.dart';
import 'package:mangayomi/modules/player/utils/picked_copy.dart';
import 'package:mangayomi/modules/player/utils/videos_ahead.dart';
import 'package:mangayomi/modules/player/widgets/other_sources.dart';
import 'package:mangayomi/modules/player/widgets/picture_panel.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/modules/reader_common/refused_chapter.dart';
import 'package:mangayomi/modules/reader_common/word_place.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/listening_memory.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/services/get_html_content.dart';
import 'package:mangayomi/services/reader/next_chapter.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

Future<void> pushMangaReaderView({
  required BuildContext context,
  required Chapter chapter,
  bool loadsOnPage = false,
}) async {
  final manga = chapter.manga.value!;
  if (!canOpenChapter(manga, chapter)) {
    _takeBack();
    final router = GoRouter.of(context);
    botToast(
      context.l10n.source_not_installed_named(manga.source ?? ''),
      second: 6,
      tone: ShioriToastTone.warning,
      actions: [
        ShioriToastAction(
          context.l10n.migrate,
          () => router.push('/migrate', extra: manga),
        ),
      ],
    );
  } else if (_opening case (:final id, :final over)?
      when id == chapter.id &&
          pendingPlace == null &&
          tappedPlace == null &&
          pendingReadAloud == null) {
    await over;
  } else {
    await _open(context, chapter, loadsOnPage: loadsOnPage);
  }
}

({int id, Future<void> over})? _opening;

Future<void> _open(
  BuildContext context,
  Chapter chapter, {
  bool loadsOnPage = false,
}) {
  final router = GoRouter.of(context);
  final putBack = _takeBack();
  final opens = loadsOnPage
      ? Future.value(true)
      : _opens(
          context,
          chapter,
          open: (context, chapter) {
            putBack();
            unawaited(_open(context, chapter));
          },
        );
  late final ({int id, Future<void> over}) mine;
  Future<void> show() async {
    final there = await opens;
    if (_opening == mine) _opening = null;
    if (!there) return;
    putBack();
    await router.push(_pageOf(chapter), extra: chapter.id!);
    _takeBack();
  }

  mine = (id: chapter.id!, over: show());
  _opening = mine;
  return mine.over;
}

Future<bool> pushReplacementMangaReaderView({
  required BuildContext context,
  required Chapter chapter,
}) async {
  final router = GoRouter.of(context);
  final from = router.state.pageKey;
  final switching = ReaderChapterNavigation.takeBack();
  final putBack = _takeBack();
  final opens = await _opens(
    context,
    chapter,
    open: (context, chapter) {
      putBack();
      if (router.state.pageKey != from) {
        unawaited(pushMangaReaderView(context: context, chapter: chapter));
        return;
      }
      switching();
      unawaited(
        pushReplacementMangaReaderView(context: context, chapter: chapter),
      );
    },
  );
  if (!opens) return false;
  switching();
  putBack();
  unawaited(router.pushReplacement(_pageOf(chapter), extra: chapter.id!));
  return true;
}

String _pageOf(Chapter chapter) => switch (chapter.manga.value!.itemType) {
  ItemType.manga => '/mangaReaderView',
  ItemType.anime => '/animePlayerView',
  ItemType.novel => '/novelReaderView',
};

VoidCallback _takeBack() {
  final (word, tapped, voice, copy, paused) = (
    pendingPlace,
    tappedPlace,
    pendingReadAloud,
    AnimePlayerSessionMixin.startsAt,
    AnimePlayerSessionMixin.opensPaused,
  );
  pendingPlace = null;
  tappedPlace = null;
  pendingReadAloud = null;
  AnimePlayerSessionMixin.startsAt = null;
  AnimePlayerSessionMixin.opensPaused = null;
  return () {
    pendingPlace ??= word;
    tappedPlace ??= tapped;
    pendingReadAloud ??= voice;
    AnimePlayerSessionMixin.startsAt ??= copy;
    AnimePlayerSessionMixin.opensPaused ??= paused;
  };
}

Future<bool> _opens(
  BuildContext context,
  Chapter chapter, {
  required void Function(BuildContext context, Chapter chapter) open,
}) async {
  final manga = chapter.manga.value!;
  final root = Navigator.of(context, rootNavigator: true).context;
  if (manga.itemType == ItemType.anime) {
    return videosCome(root, chapter, open: open);
  }
  if (manga.itemType == ItemType.manga ||
      (manga.isLocalArchive ?? false) ||
      (chapter.archivePath ?? '').isNotEmpty) {
    return true;
  }
  final container = ProviderScope.containerOf(root, listen: false);
  final asked = container.refresh(
    getHtmlContentProvider(chapter: chapter).future,
  );
  if (!await chapterOpens(
    root,
    chapter,
    asked,
    again: () => open(root, chapter),
  )) {
    return false;
  }
  textAtHand = (id: chapter.id!, text: (await asked).$1);
  return true;
}

Future<bool> videosCome(
  BuildContext from,
  Chapter episode, {
  required void Function(BuildContext context, Chapter episode) open,
}) async {
  final context = Navigator.of(from, rootNavigator: true).context;
  if ((episode.manga.value!.isLocalArchive ?? false) ||
      (PlayerSession.kept?.holds(episode) ?? false)) {
    return true;
  }
  final other = pickedTitleFor(episode);
  final asked = other == null
      ? chapterRepository.getById(episode.id!)
      : copyIn(other, episode);
  if (asked == null) return true;
  final videos = VideosForPage(
    ProviderScope.containerOf(context, listen: false),
    VideosAhead.handedTo(asked.id!) ?? asked,
  );
  final came = await chapterOpens(
    context,
    asked,
    videos.there,
    again: () => open(context, episode),
    elsewhere: ShioriToastAction(
      context.l10n.release_other_sources,
      () => unawaited(
        showPicturePanel(
          context,
          room: ValueNotifier(PanelRoom.zero),
          child: OtherSources(
            episode: episode,
            failed: true,
            at: () => keptPlaceOf(episode),
            onOpen: (copy) => open(context, copy),
          ),
        ),
      ),
    ),
  );
  if (!came) videos.drop();
  return came;
}
