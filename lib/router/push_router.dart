import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/modules/reader_common/refused_chapter.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/reader/next_chapter.dart';
import 'package:shiori/shiori.dart';

Future<void> pushMangaReaderView({
  required BuildContext context,
  required Chapter chapter,
}) async {
  final manga = chapter.manga.value!;
  if (canOpenChapter(manga, chapter)) {
    switch (manga.itemType) {
      case ItemType.manga:
        await context.push('/mangaReaderView', extra: chapter.id!);
        break;
      case ItemType.anime:
        await context.push('/animePlayerView', extra: chapter.id!);
        break;
      case ItemType.novel:
        await (_opening ??= _openNovel(context, chapter));
        break;
    }
  } else {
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
  }
}

Future<void>? _opening;

Future<void> _openNovel(BuildContext context, Chapter chapter) async {
  final router = GoRouter.of(context);
  final Future<void> read;
  try {
    if (!await _novelOpens(router, context, chapter)) return;
    read = router.push('/novelReaderView', extra: chapter.id!);
  } finally {
    _opening = null;
  }
  await read;
}

Future<bool> _novelOpens(
  GoRouter router,
  BuildContext context,
  Chapter chapter,
) async {
  final from = router.state.pageKey;
  final opens = await novelOpens(
    Navigator.of(context, rootNavigator: true),
    chapter,
  );
  return opens && router.state.pageKey == from;
}

Future<bool> pushReplacementMangaReaderView({
  required BuildContext context,
  required Chapter chapter,
}) async {
  switch (chapter.manga.value!.itemType) {
    case ItemType.manga:
      context.pushReplacement('/mangaReaderView', extra: chapter.id!);
    case ItemType.anime:
      context.pushReplacement('/animePlayerView', extra: chapter.id!);
    case ItemType.novel:
      final router = GoRouter.of(context);
      final switching = ReaderChapterNavigation.consume();
      if (!await _novelOpens(router, context, chapter)) return false;
      if (switching) ReaderChapterNavigation.markNavigatingToChapter();
      unawaited(router.pushReplacement('/novelReaderView', extra: chapter.id!));
  }
  return true;
}
