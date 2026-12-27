import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:mangayomi/eval/aidoku/service.dart';
import 'package:mangayomi/eval/http_response_extensions.dart';
import 'package:mangayomi/eval/mihon/install_metadata.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/extension_preferences_service.dart';
import 'package:mangayomi/services/extension_update.dart';
import 'package:mangayomi/services/fetch_sources_list.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/services/source_workers.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/log/logger.dart';

Future<({List<String> updated, List<String> failed})> applyExtensionUpdates({
  required Map<int, List<ExtensionOffer>> offers,
  required Set<String> readRepos,
  required bool autoUpdate,
  required String androidProxyServer,
  required ItemType itemType,
}) async {
  final updated = <String>[];
  final failed = <String>[];
  for (final listed in sourceRepository.getAddedByItemType(itemType)) {
    // Read the row again, earlier installs took a while
    final installed = await _stillInstalled(listed);
    if (installed == null) continue;
    if ((installed.isLocal ?? false) || !sourceRunsHere(installed)) continue;
    final offer = chooseUpdate(installed, offers[installed.id] ?? const []);
    if (offer == null) {
      final from = (installed.updateRepo ?? installed.repo)?.jsonUrl;
      final pending =
          installed.updateRepo != null ||
          compareVersions(
                installed.version ?? '',
                installed.versionLast ?? '',
              ) <
              0;
      if (pending && (from == null || readRepos.contains(from))) {
        await _dropUpdate(installed);
      }
      continue;
    }
    final foreign =
        installed.repo != null && !isSameRepo(offer.repo, installed.repo);
    if (autoUpdate && !foreign) {
      try {
        await updateSource(
          offer.listing,
          androidProxyServer,
          offer.repo,
          itemType,
          onlyIfInstalled: true,
        );
        updated.add(installed.name ?? '');
        continue;
      } catch (e, st) {
        failed.add(installed.name ?? '');
        AppLogger.log(
          'applyExtensionUpdates: ${installed.name} did not update: $e\n$st',
          logLevel: LogLevel.error,
        );
      }
    }
    final current = await _stillInstalled(installed);
    if (current == null) continue;
    if (current.versionLast == offer.listing.version &&
        isSameRepo(current.updateRepo, offer.repo)) {
      continue;
    }
    await sourceRepository.change(
      [current],
      (s) => s
        ..versionLast = offer.listing.version
        ..updateRepo = offer.repo,
    );
  }
  return (updated: updated, failed: failed);
}

Future<Source?> _stillInstalled(Source source) async {
  final current = await sourceRepository.findByIdAsync(source.id!);
  return current != null && (current.isAdded ?? false) ? current : null;
}

Future<bool> installExtensionUpdate({
  required Source installed,
  required List<Repo> repos,
  required String androidProxyServer,
  required ItemType itemType,
  RepoSourcesFetcher fetchSources = fetchRepoSources,
}) async {
  final anyVersion = (installed.sourceCode ?? '').isEmpty;
  final toAsk = reposForUpdate(repos, installed, anyVersion: anyVersion);
  Object? failure;
  StackTrace? failureStack;
  for (final repo in toAsk) {
    final List<Source> listed;
    try {
      listed = await fetchSources(repo: repo, itemType: itemType);
    } catch (e, st) {
      failure = e;
      failureStack = st;
      continue;
    }
    final listing = listed.where((s) => s.id == installed.id).firstOrNull;
    if (listing == null || (listing.sourceCodeUrl ?? '').isEmpty) continue;
    final newer =
        compareVersions(installed.version ?? '', listing.version ?? '') < 0;
    if (!anyVersion && !newer) continue;
    await updateSource(listing, androidProxyServer, repo, itemType);
    return true;
  }
  if (failure != null) {
    Error.throwWithStackTrace(failure, failureStack!);
  }
  await _dropUpdate(installed);
  return false;
}

Future<void> _dropUpdate(Source installed) => sourceRepository.change(
  [installed],
  (s) => s
    ..versionLast = s.version
    ..updateRepo = null,
);

const _extensionRequestTimeout = Duration(seconds: 60);

Future<void> updateSource(
  Source source,
  String androidProxyServer,
  Repo? repo,
  ItemType itemType, {
  bool onlyIfInstalled = false,
}) async {
  final http = MClient.init(reqcopyWith: {'useDartHttpClient': true});
  final req = await http
      .get(Uri.parse(source.sourceCodeUrl!))
      .timeout(_extensionRequestTimeout);
  if (req.statusCode != 200) {
    throw localizedMessage(
      (l10n) => l10n.download_failed_for(
        source.name ?? '',
        failureInWords(Exception('HTTP ${req.statusCode}')),
      ),
    );
  }
  final sourceCode =
      (source.sourceCodeLanguage == SourceCodeLanguage.mihon ||
          source.sourceCodeLanguage == SourceCodeLanguage.aidoku)
      ? base64.encode(req.bodyBytes)
      : req.text;

  Map<String, String> headers = {};
  bool? supportLatest;
  FilterList? filterList;
  List<SourcePreference>? preferenceList;
  source.sourceCode = sourceCode;
  if (source.sourceCodeLanguage == SourceCodeLanguage.mihon) {
    headers = await fetchHeadersDalvik(http, source, androidProxyServer);
    supportLatest = await fetchSupportLatestDalvik(
      http,
      source,
      androidProxyServer,
    );
    filterList = await fetchFilterListDalvik(http, source, androidProxyServer);
    preferenceList = await fetchPreferencesDalvik(
      http,
      source,
      androidProxyServer,
    );
  } else if (source.sourceCodeLanguage == SourceCodeLanguage.aidoku) {
    final service = AidokuExtensionService(source);
    try {
      headers = service.getHeaders();
      filterList = await service.fetchFilterList();
      if (service.processesPages) {
        throw localizedMessage(
          (l10n) => l10n.source_scrambles_pages(source.name ?? ''),
        );
      }
      supportLatest = service.supportsLatest;
    } finally {
      service.dispose();
    }
  } else {
    headers = await sourceWorkers.getHeaders(source: source);
  }

  final before = await sourceRepository.latest(source.id!);
  if (onlyIfInstalled && !(before?.isAdded ?? false)) return;
  final declared =
      preferenceList == null ||
          before?.preferenceList == null ||
          before!.isAdded != true
      ? const <SourcePreference>[]
      : await fetchPreferencesDalvik(
          http,
          before,
          androidProxyServer,
        ).catchError((_) => const <SourcePreference>[]);

  Source? replaced;
  Source? stored;
  await sourceRepository.merge([source], (listing, now) {
    final installed = now?.isAdded ?? false;
    if (onlyIfInstalled && !installed) return null;
    if (installed) replaced = now;
    final chosen = installed ? now!.preferenceList : null;
    final preferences = preferenceList != null && chosen != null
        ? keepChoices(
            [
              for (final saved in jsonDecode(chosen) as List)
                SourcePreference.fromJson(saved),
            ],
            declared,
            preferenceList,
          )
        : preferenceList;
    return stored = listedRow(listing, repo ?? now?.repo, itemType)
      ..headers = jsonEncode(headers)
      ..supportLatest = supportLatest
      ..filterList = filterList != null ? jsonEncode(filterList.toJson()) : null
      ..preferenceList = preferences != null
          ? jsonEncode([for (final one in preferences) one.toJson()])
          : null
      ..isAdded = true
      ..isActive = now?.isActive ?? true
      ..isPinned = now?.isPinned ?? false
      ..lastUsed = now?.lastUsed ?? false
      ..sourceCode = sourceCode;
  });
  if ((replaced, stored) case (final old?, final updated?)) {
    await refreshStoredPreferences(old, updated);
  }
}
