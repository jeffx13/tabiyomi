import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/modules/updates/providers/updates_last_seen_provider.dart';
import 'package:mangayomi/modules/updates/update_errors_screen.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/library_updater.dart';
import 'package:mangayomi/services/update_errors_provider.dart';
import 'package:mangayomi/utils/connectivity.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

void _showUpdates(ItemType itemType) {
  updatesKindAsked.value = itemType;
  final hidden = settingsRepository.current.hideItems ?? const <String>[];
  hidden.contains('/updates')
      ? navigatorKey.currentContext?.push('/updates')
      : navigatorKey.currentContext?.go('/updates');
}

void _showErrors() => navigatorKey.currentState?.push(
  createRoute(page: const UpdateErrorsScreen()),
);

void Function(String check, Manga manga) updateAfterCheck(
  ProviderContainer container,
) =>
    (check, manga) => siteChecks.waitFor(
      check,
      () => _updateAgain(container, manga.id!),
      who: manga.id,
    );

final _letIn = <int>{};

void _updateAgain(ProviderContainer container, int mangaId) {
  _letIn.add(mangaId);
  if (_letIn.length > 1) return;
  void start() {
    final titles = mangaRepository.getAllByIds([..._letIn]).nonNulls.toList();
    _letIn.clear();
    if (titles.isEmpty) return;
    unawaited(_update(container, titles, titles.first.itemType));
  }

  if (!container.read(libraryUpdateProvider)) return scheduleMicrotask(start);
  late final ProviderSubscription<bool> running;
  running = container.listen(libraryUpdateProvider, (_, runs) {
    if (runs) return;
    running.close();
    // Start after the old run has returned
    scheduleMicrotask(start);
  });
}

Future<void> updateLibrary({
  required WidgetRef ref,
  required BuildContext context,
  required List<Manga> mangaList,
  required ItemType itemType,
  bool wholeLibrary = false,
}) => _update(
  ProviderScope.containerOf(context, listen: false),
  mangaList,
  itemType,
  wholeLibrary: wholeLibrary,
);

Future<void> _update(
  ProviderContainer container,
  List<Manga> mangaList,
  ItemType itemType, {
  bool wholeLibrary = false,
}) async {
  mangaList = [
    for (final m in mangaList)
      if (!(m.isLocalArchive ?? false)) m,
  ];
  final itemtype = itemType.name[0].toUpperCase() + itemType.name.substring(1);
  AppLogger.log("Starting $itemtype library update...");
  if (mangaList.isEmpty) {
    AppLogger.log("$itemtype library is empty. Nothing to update.");
    return;
  }
  final notifier = container.read(libraryUpdateProvider.notifier);
  final l10n = localizedMessage((l10n) => l10n);
  if (container.read(libraryUpdateProvider)) {
    botToast(
      l10n.library_update_running,
      second: 5,
      actions: [ShioriToastAction(l10n.stop, notifier.stop)],
    );
    return;
  }
  notifier.begin();
  VoidCallback? dismissToast;
  final LibraryUpdateResult result;
  try {
    if (await isOffline()) {
      botToast(l10n.no_internet, second: 5, tone: ShioriToastTone.warning);
      return;
    }
    BackgroundWork.startedByPerson(BackgroundWorkKind.libraryUpdate);
    (String, double?) at(int done, int failed, int total) => (
      l10n.library_update_progress(done, failed, total),
      done == 0 ? null : done / total,
    );
    final progress = ValueNotifier(at(0, 0, mangaList.length));
    dismissToast = botToast(
      l10n.background_updating_library,
      progress: progress,
      second: 86400,
      dismissDirections: [DismissDirection.none],
      actions: [ShioriToastAction(l10n.stop, notifier.stop)],
    );
    result = await notifier.runUpdate(
      mayGoOn: () async => !await isOffline(),
      mangaList: mangaList,
      itemtype: itemtype,
      wholeLibrary: wholeLibrary,
      onProgress: (done, failed, total) =>
          progress.value = at(done, failed, total),
      onCheck: updateAfterCheck(container),
      onLateDownloads: () => restartQueue(container),
    );
  } finally {
    dismissToast?.call();
    notifier.end();
  }
  if (wholeLibrary && !result.stopped) {
    unawaited(
      settingsRepository.update((s) => noteLibraryChecked(s, [itemType])),
    );
  }
  if (result.queued > 0) restartQueue(container);
  final failed = result.failures.length - result.waiting;
  container
      .read(updateErrorsProvider.notifier)
      .merge(result.attempted, result.failures);
  final found = result.found;
  final cutOff = result.cutOffAt != null;
  if (result.stopped && found.isEmpty) {
    if (cutOff) {
      botToast(l10n.no_internet, second: 5, tone: ShioriToastTone.warning);
    }
    return;
  }
  final episodes = found[ItemType.anime];
  final chapters = [?found[ItemType.manga], ?found[ItemType.novel]];
  final shown = found.isEmpty || found.containsKey(itemType)
      ? itemType
      : found.keys.first;
  botToast(
    [
      if (chapters.isNotEmpty || found.isEmpty && itemType != ItemType.anime)
        l10n.library_update_found(
          chapters.map((f) => f.chapters).sum,
          chapters.map((f) => f.titles).sum,
        ),
      if (episodes != null || found.isEmpty && itemType == ItemType.anime)
        l10n.library_update_found_episodes(
          episodes?.chapters ?? 0,
          episodes?.titles ?? 0,
        ),
      if (result.skipped > 0) l10n.library_update_skipped(result.skipped),
      if (failed > 0) l10n.update_failed_count(failed),
      if (cutOff) l10n.no_internet,
    ].join('\n'),
    second: failed > 0 ? 10 : 5,
    actions: [
      if (failed > 0) ShioriToastAction(l10n.update_errors, _showErrors),
      if (found.isNotEmpty)
        ShioriToastAction(l10n.view, () => _showUpdates(shown)),
    ],
  );
}
