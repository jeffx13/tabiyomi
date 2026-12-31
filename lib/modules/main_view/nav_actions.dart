import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/main_view/current_kind.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:mangayomi/modules/updates/providers/new_updates_provider.dart';
import 'package:mangayomi/modules/widgets/desktop_keys.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/reader/next_chapter.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';

bool isNotHiddenLibOnTv(String nav) =>
    nav != "/MangaLibrary" && nav != "/NovelLibrary";

ItemType? itemTypeForNavDest(String dest) => switch (dest) {
  "/MangaLibrary" => ItemType.manga,
  "/AnimeLibrary" => ItemType.anime,
  "/NovelLibrary" => ItemType.novel,
  _ => null,
};

const navDoubleTapWindow = Duration(milliseconds: 450);

bool isReadingScreen(String? location) => const {
  '/mangaReaderView',
  '/animePlayerView',
  '/novelReaderView',
}.contains(location);

History? latestToResume([ItemType? itemType]) =>
    historyRepository.getLatestHistory(
      itemType,
      (settingsRepository.currentOrNull?.removedLocalFolders ?? const [])
          .toSet(),
    );

Future<void> resumeLatestHistory(
  BuildContext context, [
  ItemType? itemType,
]) async {
  final history = latestToResume(itemType);
  if (history != null && history.chapterId != null) {
    final last = chapterRepository.findByIdSync(history.chapterId!);
    final manga = last?.manga.value;
    if (last != null && manga != null) {
      final chapter = pickUpAfter(manga, last)..manga.value ??= manga;
      await pushMangaReaderView(context: context, chapter: chapter);
      return;
    }
  }
  if (context.mounted) {
    botToast(context.l10n.nothing_to_resume, second: 2);
  }
}

bool isNavDoubleTap<T>(
  T current,
  T? last,
  DateTime? lastTapTime,
  DateTime now,
) {
  return current == last &&
      lastTapTime != null &&
      now.difference(lastTapTime) < navDoubleTapWindow;
}

void scrollTabToTop(BuildContext shell) {
  void visit(Element element) {
    if (element case StatefulElement(state: final ScrollableState list)
        when axisDirectionToAxis(list.axisDirection) == Axis.vertical) {
      if (isOnScreen(element)) {
        list.position.animateTo(
          list.position.minScrollExtent,
          duration: const Duration(seconds: 1),
          curve: Curves.easeOutCirc,
        );
      }
      return;
    }
    element.visitChildElements(visit);
  }

  shell.visitChildElements(visit);
}

void openHistory(BuildContext context, ItemType kind) {
  final container = ProviderScope.containerOf(context, listen: false);
  container.read(activityKindProvider.notifier).show(kind);
  container.read(visibleNavDestinationsProvider).contains('/history')
      ? context.go('/history')
      : context.push('/history');
}

void openNavDestination(
  BuildContext context,
  WidgetRef ref,
  String destination, {
  required bool isDoubleTap,
}) {
  final visible = ref.read(visibleNavDestinationsProvider);
  final target =
      destination == NavGroup.activity &&
          visible.contains('/updates') &&
          ref.read(updatesBadgeProvider) > 0
      ? '/updates'
      : resolveNavDestination(
          destination,
          visible: visible,
          lastVisited: destination == NavGroup.library
              ? libraryRouteFor(ref.read(currentKindProvider))
              : ref.read(lastNavMemberProvider)[destination],
        );
  if (isDoubleTap &&
      (target == '/history' || destination == NavGroup.activity)) {
    unawaited(resumeLatestHistory(context, ref.read(activityKindProvider)));
    return;
  }
  final itemType = itemTypeForNavDest(target);
  if (isDoubleTap && itemType != null) {
    context.push('/globalSearch', extra: (null, itemType));
    return;
  }
  if (target == ref.read(routerCurrentLocationStateProvider)) {
    scrollTabToTop(context);
    return;
  }
  GoRouter.of(context).go(target);
}
