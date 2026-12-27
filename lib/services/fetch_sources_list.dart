import 'package:collection/collection.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/extension_store_service.dart';
import 'package:mangayomi/services/extension_update.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/utils/error_toast.dart';

typedef RepoSourcesFetcher = Future<List<Source>> Function({
  required Repo repo,
  required ItemType itemType,
});

class RepoIndexCache {
  RepoIndexCache([this._fetch = fetchRepoSources]);

  final RepoSourcesFetcher _fetch;
  final _indexes = <String, Future<List<Source>>>{};

  Future<List<Source>> call({required Repo repo, required ItemType itemType}) =>
      _indexes.putIfAbsent(
        '${itemType.name}\n${repo.jsonUrl}',
        () => _fetch(repo: repo, itemType: itemType),
      );
}

final _reading = <String, Future<List<Source>>>{};

Future<List<Source>> fetchRepoIndex(String url) => _reading[url] ??=
    ExtensionStoreService.fetchStore(
      url,
      MClient.init(reqcopyWith: {'useDartHttpClient': true}),
    ).then((store) => store.sources).whenComplete(() {
      _reading.remove(url);
    });

Future<List<Source>> runnableSources(
  List<Source> index,
  ItemType itemType,
) async {
  final info = await PackageInfo.fromPlatform();
  return index
      .where(
        (source) =>
            source.itemType == itemType &&
            (source.sourceCodeLanguage == SourceCodeLanguage.aidoku ||
                source.sourceCodeLanguage == SourceCodeLanguage.lnreader ||
                source.appMinVerReq == null ||
                source.appMinVerReq!.isEmpty ||
                compareVersions(info.version, source.appMinVerReq!) > -1),
      )
      .toList();
}

Future<List<Source>> fetchRepoSources({
  required Repo repo,
  required ItemType itemType,
}) async {
  final url = repo.jsonUrl;
  if (url == null) return [];
  return runnableSources(await fetchRepoIndex(url), itemType);
}

Future<void> recordRepoSources(
  List<Source> listed,
  Repo repo,
  ItemType itemType, {
  List<Repo> repos = const [],
}) async {
  if (repo.name == null ||
      repo.name!.isEmpty ||
      repo.name == '.dist' ||
      repo.name == 'dist') {
    final uri = Uri.tryParse(repo.jsonUrl ?? '');
    if (uri != null &&
        uri.host == 'raw.githubusercontent.com' &&
        uri.pathSegments.length >= 2) {
      repo.name = uri.pathSegments[1];
    }
  }
  final off = await _languagesOff(itemType);
  await sourceRepository.merge(
    [for (final source in listed) listedRow(source, repo, itemType)],
    (row, existing) {
      if (existing == null) {
        return row..isActive = !off.contains(row.lang?.toLowerCase());
      }
      if ((existing.isAdded ?? false) || (existing.isLocal ?? false)) {
        return null;
      }
      final theirs =
          existing.repo != null &&
          !isSameRepo(existing.repo, repo) &&
          (repos.isEmpty || repos.any((r) => isSameRepo(r, existing.repo))) &&
          compareVersions(existing.version ?? '', row.version ?? '') >= 0;
      if (theirs || _sameListing(existing, row)) return null;
      return row
        ..isActive = existing.isActive
        ..isPinned = existing.isPinned
        ..lastUsed = existing.lastUsed;
    },
  );
}

Future<Set<String>> _languagesOff(ItemType itemType) async {
  final off = <String>{}, on = <String>{};
  for (final s in await sourceRepository.getNonLocalByItemType(itemType)) {
    (s.isActive ?? true ? on : off).add((s.lang ?? '').toLowerCase());
  }
  return off.difference(on);
}

List<Object?> _listingOf(Source s) => [
  s.name,
  s.lang,
  s.baseUrl,
  s.apiUrl,
  s.version,
  s.sourceCodeUrl,
  s.sourceCodeLanguage,
  s.iconUrl,
  s.typeSource,
  s.dateFormat,
  s.dateFormatLocale,
  s.hasCloudflare,
  s.isNsfw,
  s.isFullData,
  s.appMinVerReq,
  s.additionalParams,
  s.notes,
  s.isObsolete,
  s.repo,
];

bool _sameListing(Source a, Source b) =>
    const ListEquality<Object?>().equals(_listingOf(a), _listingOf(b));

Future<void> settleListings({
  required List<Repo> repos,
  required Iterable<Repo> read,
  required Set<int> offered,
  required ItemType itemType,
}) async {
  final gone = <int>[];
  final changed = <Source>[];
  for (final source in await sourceRepository.getNonLocalByItemType(itemType)) {
    final obsolete = !offered.contains(source.id);
    final installed = source.isAdded ?? false;
    if (obsolete && !read.any((r) => isSameRepo(r, source.repo))) {
      final orphan = !repos.any((r) => isSameRepo(r, source.repo));
      if (orphan && !installed) gone.add(source.id!);
      continue;
    }
    if (obsolete && !installed) {
      gone.add(source.id!);
    } else if (source.isObsolete != obsolete) {
      changed.add(source);
    }
  }
  if (changed.isNotEmpty) {
    await sourceRepository.change(
      changed,
      (s) => s.isObsolete = !offered.contains(s.id),
    );
  }
  if (gone.isNotEmpty) await sourceRepository.deleteAll(gone);
}

/// Trust only the old address's redirect, never a matching repo name
Future<void> followMovedRepos({
  required List<Repo> repos,
  required Map<int, List<ExtensionOffer>> offers,
  required ItemType itemType,
  Future<String?> Function(String url)? resolveIndexUrl,
}) async {
  final installed = sourceRepository.getAddedByItemType(itemType);
  final resolve = resolveIndexUrl ?? _resolveIndexUrl;
  for (final url in movedOriginCandidates(installed, repos, offers)) {
    final resolved = await resolve(url);
    if (resolved == null) continue;
    final current = repos
        .where((r) => isSameRepo(r, Repo(jsonUrl: resolved)))
        .firstOrNull;
    if (current == null) continue;
    await sourceRepository.change(
      installed.where((s) => s.repo?.jsonUrl == url),
      (s) => s.repo = current,
    );
  }
}

Future<String?> _resolveIndexUrl(String url) async {
  final http = MClient.init(reqcopyWith: {'useDartHttpClient': true});
  try {
    return (await ExtensionStoreService.fetchStore(url, http)).indexUrl;
  } catch (error, stack) {
    recordError(error, stack: stack, source: 'follow moved repository');
    return null;
  }
}

Source listedRow(Source source, Repo? repo, ItemType itemType) => Source()
  ..sourceCodeUrl = source.sourceCodeUrl
  ..id = source.id
  ..sourceCode = source.sourceCode
  ..apiUrl = source.apiUrl
  ..baseUrl = source.baseUrl
  ..dateFormat = source.dateFormat
  ..dateFormatLocale = source.dateFormatLocale
  ..hasCloudflare = source.hasCloudflare
  ..iconUrl = source.iconUrl
  ..typeSource = source.typeSource
  ..lang = source.lang
  ..isNsfw = source.isNsfw
  ..name = source.name
  ..version = source.version
  ..versionLast = source.version
  ..itemType = itemType
  ..sourceCodeLanguage = source.sourceCodeLanguage
  ..isFullData = source.isFullData ?? false
  ..appMinVerReq = source.appMinVerReq
  ..additionalParams = source.additionalParams ?? ''
  ..isObsolete = false
  ..notes = source.notes
  ..repo = repo
  ..updatedAt = DateTime.now().millisecondsSinceEpoch;
