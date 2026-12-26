import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_repository.dart';

class ExtensionOffer {
  const ExtensionOffer(this.repo, this.listing);

  final Repo repo;
  final Source listing;
}

bool isSameRepo(Repo? a, Repo? b) {
  final key = _indexKey(a);
  return key.isNotEmpty && key == _indexKey(b);
}

String _indexKey(Repo? repo) {
  final url = (repo?.jsonUrl ?? '').trim().toLowerCase();
  return url.endsWith('/') ? url.substring(0, url.length - 1) : url;
}

bool hasUpdate(Source source) =>
    (source.isAdded ?? false) &&
    !(source.isObsolete ?? false) &&
    sourceRunsHere(source) &&
    compareVersions(source.version ?? '', source.versionLast ?? '') < 0;

ExtensionOffer? chooseUpdate(
  Source installed,
  Iterable<ExtensionOffer> offers,
) {
  final installedVersion = installed.version ?? '';
  final newer = [
    for (final offer in offers)
      if (compareVersions(installedVersion, offer.listing.version ?? '') < 0)
        offer,
  ];
  if (newer.isEmpty) return null;
  final origin = installed.repo;
  final fromOrigin = [
    for (final offer in newer)
      if (isSameRepo(offer.repo, origin)) offer,
  ];
  return _newest(fromOrigin.isNotEmpty ? fromOrigin : newer);
}

ExtensionOffer _newest(List<ExtensionOffer> offers) => offers.reduce(
  (a, b) =>
      compareVersions(a.listing.version ?? '', b.listing.version ?? '') < 0
      ? b
      : a,
);

bool isForeignUpdate(Source source) =>
    source.updateRepo != null &&
    source.repo != null &&
    !isSameRepo(source.updateRepo, source.repo);

String repoLabel(Repo? repo, Repo? other) {
  final name = repo?.name ?? '';
  if (name.isNotEmpty && name != other?.name) return name;
  return Uri.tryParse(repo?.jsonUrl ?? '')?.host ?? name;
}

List<Repo> reposForUpdate(
  List<Repo> repos,
  Source installed, {
  required bool anyVersion,
}) {
  final target = [
    for (final known in [installed.updateRepo, installed.repo])
      ...repos.where((r) => isSameRepo(r, known)),
  ].firstOrNull;
  if (target == null) return repos;
  if (!anyVersion) return [target];
  return [target, ...repos.where((r) => !isSameRepo(r, target))];
}

Set<String> movedOriginCandidates(
  Iterable<Source> installed,
  List<Repo> repos,
  Map<int, List<ExtensionOffer>> offers,
) {
  final candidates = <String>{};
  for (final source in installed) {
    final origin = source.repo;
    final url = origin?.jsonUrl ?? '';
    if (url.isEmpty || repos.any((r) => isSameRepo(r, origin))) continue;
    if (chooseUpdate(source, offers[source.id] ?? const []) != null) {
      candidates.add(url);
    }
  }
  return candidates;
}

int compareVersions(String version1, String version2) {
  final (core1, preRelease1) = _splitVersion(version1);
  final (core2, preRelease2) = _splitVersion(version2);

  final v1Parts = core1.split('.');
  final v2Parts = core2.split('.');
  final maxLength = v1Parts.length > v2Parts.length
      ? v1Parts.length
      : v2Parts.length;

  for (var i = 0; i < maxLength; i++) {
    final v1Value = i < v1Parts.length ? (int.tryParse(v1Parts[i]) ?? 0) : 0;
    final v2Value = i < v2Parts.length ? (int.tryParse(v2Parts[i]) ?? 0) : 0;

    final comparison = v1Value.compareTo(v2Value);
    if (comparison != 0) return comparison;
  }

  return _comparePreReleases(preRelease1, preRelease2);
}

(String, String) _splitVersion(String version) {
  final clean = version
      .trim()
      .replaceFirst(RegExp(r'^[vV]'), '')
      .split('+')
      .first;
  final dash = clean.indexOf('-');
  if (dash == -1) return (clean, '');
  return (clean.substring(0, dash), clean.substring(dash + 1).toLowerCase());
}

int _comparePreReleases(String preRelease1, String preRelease2) {
  if (preRelease1 == preRelease2) return 0;
  if (preRelease1.isEmpty) return 1;
  if (preRelease2.isEmpty) return -1;

  final v1Parts = preRelease1.split('.');
  final v2Parts = preRelease2.split('.');
  final minLength = v1Parts.length < v2Parts.length
      ? v1Parts.length
      : v2Parts.length;

  for (var i = 0; i < minLength; i++) {
    final v1Value = int.tryParse(v1Parts[i]);
    final v2Value = int.tryParse(v2Parts[i]);

    final int comparison;
    if (v1Value != null && v2Value != null) {
      comparison = v1Value.compareTo(v2Value);
    } else if (v1Value != null) {
      comparison = -1;
    } else if (v2Value != null) {
      comparison = 1;
    } else {
      comparison = v1Parts[i].compareTo(v2Parts[i]).sign;
    }
    if (comparison != 0) return comparison;
  }

  return v1Parts.length.compareTo(v2Parts.length);
}
