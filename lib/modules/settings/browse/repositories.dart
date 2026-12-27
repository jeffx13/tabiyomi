import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/extension_update.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/item_type_localization.dart';

final repoSourceCountsProvider =
    StreamProvider.family<Map<String?, ({int sources, int updates})>, ItemType>(
      (ref, itemType) {
        return sourceRepository.watchByItemType(itemType).map((sources) {
          final counts = <String?, ({int sources, int updates})>{};
          void count(String? url, {int sources = 0, int updates = 0}) {
            final old = counts[url] ?? (sources: 0, updates: 0);
            counts[url] = (
              sources: old.sources + sources,
              updates: old.updates + updates,
            );
          }

          for (final source in sources) {
            if (!sourceRunsHere(source)) continue;
            count(source.repo?.jsonUrl, sources: 1);
            if (hasUpdate(source)) {
              count((source.updateRepo ?? source.repo)?.jsonUrl, updates: 1);
            }
          }
          return counts;
        });
      },
    );

typedef RepositoryContents = ({List<(ItemType, int)> sources, int updates});

final repositoryContentsProvider = Provider.autoDispose
    .family<RepositoryContents, String?>((ref, address) {
      var updates = 0;
      final kinds = <(ItemType, int)>[];
      for (final type in ItemType.values) {
        final byUrl = ref.watch(repoSourceCountsProvider(type)).asData?.value;
        var sources = 0;
        for (final MapEntry(key: url, value: count) in (byUrl ?? {}).entries) {
          if (!isSameRepo(Repo(jsonUrl: url), Repo(jsonUrl: address))) continue;
          sources += count.sources;
          updates += count.updates;
        }
        if (sources > 0) kinds.add((type, sources));
      }
      kinds.sort((a, b) => b.$2.compareTo(a.$2));
      return (sources: kinds, updates: updates);
    });

String repositoryBrings(AppLocalizations l10n, RepositoryContents contents) => [
  for (final (type, count) in contents.sources)
    '${type.localized(l10n)} $count',
  if (contents.sources.isEmpty) l10n.n_sources(0),
  if (contents.updates > 0) l10n.n_updates(contents.updates),
].join(' · ');

String repositoryName(AppLocalizations l10n, Repo repo) {
  if (repo.name case final name?
      when name.isNotEmpty && !name.endsWith('.json')) {
    return name;
  }
  final address = repo.jsonUrl;
  if (address == null) return l10n.invalid_repo_source;
  return address
          .replaceAll(RegExp(r'/[^/]+\.json$'), '')
          .split('/')
          .where((part) => part.isNotEmpty)
          .lastOrNull ??
      address;
}

String? repositoryAddress(String text) {
  final typed = text.trim();
  final whole = typed.contains('://');
  final address = whole ? typed : 'https://$typed';
  final uri = Uri.tryParse(address);
  if (uri == null || uri.scheme != 'http' && uri.scheme != 'https') return null;
  return (whole ? uri.host.isNotEmpty : uri.host.contains('.'))
      ? address
      : null;
}

bool isRepositoryAdded(WidgetRef ref, String address) => ref
    .read(allRepositoriesProvider)
    .any((r) => isSameRepo(r, Repo(jsonUrl: address)));

Future<({RepoInfo? added, String? error})> addRepositoryAt(
  ProviderContainer container,
  AppLocalizations l10n,
  String address, {
  bool Function()? wanted,
}) async {
  try {
    final info = await container.read(
      getRepoInfosProvider(jsonUrl: address).future,
    );
    if (wanted?.call() == false) return (added: null, error: null);
    if (info == null) return (added: null, error: l10n.unsupported_repo);
    return await addRepository(container, info)
        ? (added: info, error: null)
        : (added: null, error: l10n.repo_already_exists);
  } catch (e, s) {
    recordError(e, stack: s, source: 'sourceRepositories');
    return (added: null, error: l10n.repo_unreachable);
  }
}
