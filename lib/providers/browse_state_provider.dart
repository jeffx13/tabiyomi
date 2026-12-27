import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:http/http.dart' show ClientException;
import 'package:mangayomi/providers/settings_invalidation.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/fetch_item_sources.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/extension_store_service.dart';
import 'package:mangayomi/services/m_extension_server.dart';
import 'package:mangayomi/services/extension_update.dart';
import 'package:mangayomi/utils/android_proxy_address.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:mangayomi/utils/error_toast.dart';
part 'browse_state_provider.g.dart';

@riverpod
class AndroidProxyServerState extends _$AndroidProxyServerState {
  @override
  String build() {
    ref.watch(settingsRowProvider);
    return MExtensionServerPlatform.forThisRun ??
        normalizeAndroidProxyAddress(
          settingsRepository.currentOrNull?.androidProxyServer ??
              'http://127.0.0.1:8080',
        );
  }

  void set(String value) {
    MExtensionServerPlatform.forThisRun = null;
    state = normalizeAndroidProxyAddress(value);
    settingsRepository.update((s) => s.androidProxyServer = state);
  }
}

final developerModeStateProvider = NotifierProvider<DeveloperModeState, bool>(
  DeveloperModeState.new,
);

class DeveloperModeState extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.currentOrNull?.developerMode ?? false;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.developerMode = value);
  }
}

@riverpod
class OnlyIncludePinnedSourceState extends _$OnlyIncludePinnedSourceState {
  @override
  bool build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.onlyIncludePinnedSources ?? false;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.onlyIncludePinnedSources = value);
  }
}

@riverpod
class ShowNSFWState extends _$ShowNSFWState {
  @override
  bool build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.showNSFW ?? false;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.showNSFW = value);
  }
}

@riverpod
class ShowNavDoubleTapTooltipState extends _$ShowNavDoubleTapTooltipState {
  @override
  bool build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.showNavDoubleTapTooltip ?? true;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.showNavDoubleTapTooltip = value);
  }
}

bool isRepositorySaved(Repo repo) => ItemType.values.any(
  (type) => _savedRepositories(type).any((r) => isSameRepo(r, repo)),
);

List<Repo> _savedRepositories(ItemType itemType) {
  final settings = settingsRepository.current;
  return switch (itemType) {
        ItemType.manga => settings.mangaExtensionsRepo,
        ItemType.anime => settings.animeExtensionsRepo,
        ItemType.novel => settings.novelExtensionsRepo,
      } ??
      const [];
}

@riverpod
class ExtensionsRepoState extends _$ExtensionsRepoState {
  static List<Repo> _deduplicate(List<Repo> repos) {
    final seen = <String>{};
    final result = <Repo>[];
    for (final repo in repos) {
      final key = repo.jsonUrl?.trim().toLowerCase();
      if (key != null && key.isNotEmpty) {
        if (seen.add(key)) {
          result.add(repo);
        }
      } else {
        result.add(repo);
      }
    }
    return result;
  }

  @override
  List<Repo> build(ItemType itemType) {
    ref.watch(settingsRowProvider);
    return _deduplicate(_savedRepositories(itemType));
  }

  void setVisibility(Repo repo, bool hidden) {
    final value = state.map((e) {
      if (isSameRepo(e, repo)) {
        return Repo(
          name: e.name,
          website: e.website,
          jsonUrl: e.jsonUrl,
          hidden: hidden,
        );
      }
      return e;
    }).toList();
    unawaited(set(value, refresh: false));
  }

  Future<void> set(
    List<Repo> value, {
    bool refresh = true,
    bool found = false,
  }) async {
    final deduplicated = _deduplicate(value);
    state = deduplicated;
    await settingsRepository.update(found: found, (s) {
      switch (itemType) {
        case ItemType.manga:
          s.mangaExtensionsRepo = deduplicated;
          break;
        case ItemType.anime:
          s.animeExtensionsRepo = deduplicated;
          break;
        default:
          s.novelExtensionsRepo = deduplicated;
      }
    });
    if (refresh) unawaited(_refreshSources());
  }

  Future<void> _refreshSources() async {
    if (!ref.mounted) return;
    final reading = ref.read(readingReposProvider.notifier);
    reading.set(itemType, reading: true);
    try {
      final refresh = ref.refresh(
        fetchItemSourcesListProvider(
          id: null,
          reFresh: true,
          itemType: itemType,
        ).future,
      );
      await refresh;
    } catch (error, stackTrace) {
      recordError(error, stack: stackTrace, source: 'browse_state_provider');
    } finally {
      if (ref.mounted) reading.set(itemType, reading: false);
    }
  }
}

@riverpod
class AutoUpdateExtensionsState extends _$AutoUpdateExtensionsState {
  @override
  bool build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.autoExtensionsUpdates ?? false;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.autoExtensionsUpdates = value);
  }
}

@riverpod
class CheckForExtensionsUpdateState extends _$CheckForExtensionsUpdateState {
  @override
  bool build() {
    ref.watch(settingsRowProvider);
    return settingsRepository.current.checkForExtensionUpdates ?? true;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.checkForExtensionUpdates = value);
  }
}

final allRepositoriesProvider = Provider.autoDispose<List<Repo>>((ref) {
  final all = <Repo>[];
  for (final type in ItemType.values) {
    for (final repo in ref.watch(extensionsRepoStateProvider(type))) {
      final at = all.indexWhere((r) => isSameRepo(r, repo));
      if (at < 0) {
        all.add(repo);
      } else if (!(repo.hidden ?? false)) {
        all[at] = repo;
      }
    }
  }
  return all;
});

final unansweredReposProvider = NotifierProvider<UnansweredRepos, Set<String>>(
  UnansweredRepos.new,
);

class UnansweredRepos extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void set(String url, {required bool answered}) {
    if (answered != state.contains(url)) return;
    state = answered ? ({...state}..remove(url)) : {...state, url};
  }
}

final readingReposProvider = NotifierProvider<ReadingRepos, Set<ItemType>>(
  ReadingRepos.new,
);

class ReadingRepos extends Notifier<Set<ItemType>> {
  @override
  Set<ItemType> build() => const {};

  void set(ItemType type, {required bool reading}) =>
      state = reading ? {...state, type} : ({...state}..remove(type));
}

typedef RepoInfo = ({Repo repo, Set<ItemType> kinds, bool runsHere});

Future<bool> addRepository(ProviderContainer container, RepoInfo info) async {
  final known = container
      .read(allRepositoriesProvider)
      .where((r) => isSameRepo(r, info.repo))
      .firstOrNull;
  final writes = [
    for (final type in ItemType.values.where(info.kinds.contains))
      if (container.read(extensionsRepoStateProvider(type)) case final list
          when !list.any((r) => isSameRepo(r, info.repo)))
        container.read(extensionsRepoStateProvider(type).notifier).set([
          ...list,
          known ?? info.repo,
        ]),
  ];
  await Future.wait(writes);
  return writes.isNotEmpty;
}

Future<void> removeRepository(WidgetRef ref, Repo repo) async {
  await Future.wait([
    for (final type in ItemType.values)
      if (ref.read(extensionsRepoStateProvider(type)) case final list
          when list.any((r) => isSameRepo(r, repo)))
        ref.read(extensionsRepoStateProvider(type).notifier).set([
          for (final r in list)
            if (!isSameRepo(r, repo)) r,
        ]),
  ]);
  final orphans = [
    for (final type in ItemType.values)
      for (final source in sourceRepository.getByItemType(type))
        if (isSameRepo(source.repo, repo) &&
            (source.sourceCode?.isEmpty ?? true))
          source.id!,
  ];
  if (orphans.isNotEmpty) await sourceRepository.deleteAll(orphans);
}

@riverpod
Future<RepoInfo?> getRepoInfos(Ref ref, {required String jsonUrl}) async {
  final http = MClient.init(reqcopyWith: {'useDartHttpClient': true});
  final cleanUrl = jsonUrl.trim();

  final urlsToTry = <String>[cleanUrl];
  if (!cleanUrl.endsWith('.json') && !cleanUrl.endsWith('.pb')) {
    final normalized = cleanUrl.endsWith('/')
        ? cleanUrl.substring(0, cleanUrl.length - 1)
        : cleanUrl;
    urlsToTry.addAll([
      '$normalized/index.min.json',
      '$normalized/repo.json',
      '$normalized/index.json',
      '$normalized/index_v2.json',
    ]);
  }

  for (final url in urlsToTry) {
    try {
      final result = await ExtensionStoreService.fetchStore(url, http);
      final kinds = {for (final source in result.sources) source.itemType};
      if (kinds.isEmpty) continue;
      String repoName = result.name;
      if (repoName.isEmpty ||
          repoName.endsWith('.json') ||
          repoName == '.dist' ||
          repoName == 'dist') {
        repoName = _inferRepoName(Uri.parse(url));
      }
      return (
        repo: Repo(
          name: repoName,
          website: result.website ?? url,
          jsonUrl: result.indexUrl,
        ),
        kinds: kinds,
        runsHere: result.sources.any(sourceRunsHere),
      );
    } catch (error, stackTrace) {
      if (error is IOException ||
          error is ClientException ||
          error is TimeoutException) {
        rethrow;
      }
      recordError(error, stack: stackTrace, source: 'browse_state_provider');
    }
  }
  return null;
}

String _inferRepoName(Uri uri) {
  if (uri.host == 'raw.githubusercontent.com' && uri.pathSegments.length >= 2) {
    return uri.pathSegments[1];
  }
  final segments = uri.pathSegments
      .where(
        (s) =>
            s.isNotEmpty &&
            !s.endsWith('.json') &&
            s != '.dist' &&
            s != 'dist' &&
            s != 'build' &&
            s != '.build',
      )
      .toList();
  return segments.lastOrNull ?? uri.host;
}

final usesMihonProvider = StreamProvider<bool>(
  (ref) => sourceRepository.watchAnyMihon(),
);

final isExtensionServerInstalledStreamProvider = StreamProvider<bool>((
  ref,
) async* {
  if (!isDesktop) {
    yield true;
    return;
  }
  await for (final settings in settingsRepository.watch()) {
    final jrePath = settings.jrePath ?? '';
    final serverPath = settings.extensionServerPath ?? '';
    if (jrePath.isEmpty || serverPath.isEmpty) {
      yield false;
    } else {
      yield File(jrePath).existsSync() && File(serverPath).existsSync();
    }
  }
});
