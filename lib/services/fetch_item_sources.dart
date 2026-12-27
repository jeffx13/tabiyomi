import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/extension_update.dart';
import 'package:mangayomi/services/extension_install.dart';
import 'package:mangayomi/services/fetch_sources_list.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/utils/localized_message.dart';
part 'fetch_item_sources.g.dart';

@Riverpod(keepAlive: true)
Future<void> fetchItemSourcesList(
  Ref ref, {
  int? id,
  required bool reFresh,
  required ItemType itemType,
}) async {
  if (!(ref.watch(checkForExtensionsUpdateStateProvider) || reFresh)) return;
  ref.watch(
    allRepositoriesProvider.select(
      (repos) =>
          ([for (final repo in repos) repo.jsonUrl ?? '']..sort()).join('\n'),
    ),
  );
  final repos = [...ref.read(extensionsRepoStateProvider(itemType))];
  final androidProxyServer = ref.watch(androidProxyServerStateProvider);

  if (id != null) {
    final existingSource = await sourceRepository.findByIdAsync(id);
    if (existingSource != null && (existingSource.isAdded ?? false)) {
      await installExtensionUpdate(
        installed: existingSource,
        repos: repos,
        androidProxyServer: androidProxyServer,
        itemType: itemType,
      );
      return;
    }
    if (existingSource != null &&
        (existingSource.sourceCodeUrl ?? '').isNotEmpty) {
      await updateSource(
        existingSource,
        androidProxyServer,
        existingSource.repo,
        itemType,
      );
      return;
    }
    for (final repo in repos) {
      final Source? listing;
      try {
        listing = (await fetchRepoSources(
          repo: repo,
          itemType: itemType,
        )).where((s) => s.id == id).firstOrNull;
      } catch (e) {
        AppLogger.log('fetchItemSources: $e', logLevel: LogLevel.error);
        continue;
      }
      if (listing == null || (listing.sourceCodeUrl ?? '').isEmpty) continue;
      await updateSource(listing, androidProxyServer, repo, itemType);
      return;
    }
    return;
  }

  final offers = <int, List<ExtensionOffer>>{};
  final offered = <int>{};
  final read = <Repo>[];
  final failed = <String>[];
  final all = ref.read(allRepositoriesProvider);
  final indexes = [
    for (final repo in all) fetchRepoIndex(repo.jsonUrl ?? '')..ignore(),
  ];
  final unanswered = ref.read(unansweredReposProvider.notifier);
  for (final (i, known) in all.indexed) {
    var repo = repos.where((r) => isSameRepo(r, known)).firstOrNull;
    try {
      final index = await indexes[i];
      unanswered.set(known.jsonUrl ?? '', answered: true);
      if (repo == null) {
        if (!ref.mounted || !index.any((s) => s.itemType == itemType)) continue;
        if (!ref
            .read(allRepositoriesProvider)
            .any((r) => isSameRepo(r, known))) {
          continue;
        }
        repo = known;
        repos.add(known);
        final current = ref.read(extensionsRepoStateProvider(itemType));
        await ref
            .read(extensionsRepoStateProvider(itemType).notifier)
            .set([...current, known], refresh: false, found: true);
      }
      final listed = await runnableSources(index, itemType);
      await recordRepoSources(listed, repo, itemType, repos: repos);
      read.add(repo);
      offered.addAll(
        index.where((s) => s.itemType == itemType).map((s) => s.id).nonNulls,
      );
      for (final source in listed) {
        if (source.id == null) continue;
        (offers[source.id!] ??= []).add(ExtensionOffer(repo, source));
      }
    } catch (e, st) {
      unanswered.set(known.jsonUrl ?? '', answered: false);
      if (repo != null) failed.add(repo.name ?? repo.jsonUrl ?? '?');
      AppLogger.log(
        'fetchItemSources: repo fetch failed: $e\n$st',
        logLevel: LogLevel.error,
      );
    }
  }
  if (reFresh && failed.isNotEmpty) {
    botToast(
      localizedMessage((l10n) => l10n.repositories_not_read(failed.join(', '))),
      second: 6,
    );
  }
  // Stop a replaced run, its old repo list drops new listings
  if (!ref.mounted) return;
  await followMovedRepos(repos: repos, offers: offers, itemType: itemType);
  await settleListings(
    repos: repos,
    read: read,
    offered: offered,
    itemType: itemType,
  );
  final result = await applyExtensionUpdates(
    offers: offers,
    readRepos: {for (final repo in read) repo.jsonUrl!},
    autoUpdate: ref.watch(autoUpdateExtensionsStateProvider),
    androidProxyServer: androidProxyServer,
    itemType: itemType,
  );
  if (!reFresh) {
    if (result.updated.isNotEmpty) {
      botToast(
        localizedMessage(
          (l10n) => l10n.extensions_updated(result.updated.join(', ')),
        ),
      );
    }
    if (result.failed.isNotEmpty) {
      botToast(
        localizedMessage(
          (l10n) => l10n.extensions_not_updated(result.failed.join(', ')),
        ),
        second: 6,
      );
    }
  }
}
