import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/migration/models/mass_migration_models.dart';
import 'package:mangayomi/modules/migration/services/mass_migration_service.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/discovery/title_match.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/search.dart';
import 'package:mangayomi/services/source_failure.dart';

Future<MassMigrationSearchResult> findBestMassMigrationMatch({
  required WidgetRef ref,
  required Manga manga,
  required Source destinationSource,
  String? typed,
}) async {
  final trackTitles = [...massMigrationTrackTitles(manga), ?typed];
  final queries = typed == null ? buildMassMigrationQueries(manga) : [typed];

  MassMigrationSearchResult? best;
  for (final query in queries) {
    final pages = await ref.read(
      searchProvider(
        source: destinationSource,
        page: 1,
        query: query,
        filterList: const [],
      ).future,
    );
    // Copy it, the search provider caches this list
    final candidates = [...?pages?.list];
    if (candidates.isEmpty) continue;
    final (selected, score) = _selectBestCandidate(
      manga: manga,
      trackTitles: trackTitles,
      candidates: candidates,
    );
    if (best == null || score > best.selectedScore) {
      best = MassMigrationSearchResult(
        usedQuery: query,
        candidates: candidates,
        selected: selected,
        selectedScore: score,
      );
    }
    if (score >= massMigrationPreselectScore) break;
  }

  return best ?? const MassMigrationSearchResult(candidates: []);
}

Future<MassMigrationResolvedItem> resolveMassMigrationItem({
  required WidgetRef ref,
  required Manga manga,
  required Source destinationSource,
}) async {
  try {
    final searchResult = await findBestMassMigrationMatch(
      ref: ref,
      manga: manga,
      destinationSource: destinationSource,
    );
    return await _resolveMatchedPreview(
      ref: ref,
      manga: manga,
      destinationSource: destinationSource,
      searchResult: searchResult,
    );
  } catch (error) {
    return MassMigrationResolvedItem(
      sourceItem: manga,
      searchResult: const MassMigrationSearchResult(candidates: []),
      errorMessage: failureInWords(error),
    );
  }
}

Future<MassMigrationResolvedItem> _resolveMatchedPreview({
  required WidgetRef ref,
  required Manga manga,
  required Source destinationSource,
  required MassMigrationSearchResult searchResult,
}) async {
  final selectedCandidate = searchResult.selected;
  if (selectedCandidate == null) {
    return MassMigrationResolvedItem(
      sourceItem: manga,
      searchResult: searchResult,
    );
  }

  try {
    final preview = await ref.read(
      getDetailProvider(
        url: selectedCandidate.link!,
        source: destinationSource,
      ).future,
    );
    return resolvedTo(
      manga,
      searchResult,
      picked: selectedCandidate,
      preview: preview,
      source: destinationSource,
    );
  } catch (error) {
    return MassMigrationResolvedItem(
      sourceItem: manga,
      searchResult: searchResult,
      selectedCandidate: selectedCandidate,
      errorMessage: failureInWords(error),
    );
  }
}

MassMigrationResolvedItem resolvedTo(
  Manga manga,
  MassMigrationSearchResult searchResult, {
  required MManga picked,
  required MManga preview,
  required Source source,
  bool elsewhere = false,
  bool byHand = false,
}) {
  final lost = leftBehind(manga, source, preview);
  return MassMigrationResolvedItem(
    sourceItem: manga,
    searchResult: searchResult,
    destination: elsewhere ? source : null,
    selectedCandidate: picked,
    destinationPreview: preview,
    lost: lost,
  ).ticked(
    byHand ||
        searchResult.selectedScore >= massMigrationPreselectScore &&
            !lost.place,
  );
}

List<String?> massMigrationTrackTitles(Manga manga) => [
  for (final track in trackRepository.getAllByMangaId(manga.id)) track.title,
];

List<String> _namesOf(Manga manga, Iterable<String?> trackTitles) {
  final names = <String>{};

  void add(String? value) {
    final cleaned = value?.trim();
    if (cleaned == null || cleaned.isEmpty) return;
    names.add(cleaned);
  }

  add(manga.name);
  trackTitles.forEach(add);

  final name = manga.name?.trim();
  if (name != null && name.isNotEmpty) {
    final beforeParenthesis = name.split('(').first.trim();
    if (_installment(beforeParenthesis) == _installment(name)) {
      add(beforeParenthesis);
    }
    for (final match in RegExp(r'\(([^)]+)\)').allMatches(name)) {
      add(match.group(1));
    }
  }

  return names.toList();
}

List<String> buildMassMigrationQueries(Manga manga) {
  final queries = _namesOf(manga, massMigrationTrackTitles(manga)).toSet();
  final name = manga.name?.trim() ?? '';
  final seasonless = withoutSeason(name);
  if (seasonless.isNotEmpty) queries.add(seasonless);
  final main = name.split(RegExp(r'\s*[:|/]\s*|\s+-\s+')).first.trim();
  if (main.isNotEmpty) queries.add(main);
  final beforeParenthesis = name.split('(').first.trim();
  if (beforeParenthesis.isNotEmpty) queries.add(beforeParenthesis);
  return queries.toList();
}

final _numbered = RegExp(r'(?<![0-9])[0-9]{1,3}$|(?<= )(?:ii|iii|iv|vi{0,3})$');
const _roman = ['ii', 'iii', 'iv', 'v', 'vi', 'vii', 'viii'];

(int, int) _installment(String title) {
  final key = showKey(title);
  var season = key.season;
  if (season == 1) {
    final name = normalizeTitle(withoutSeason(title));
    final found = _numbered.firstMatch(name)?.group(0);
    if (found != null) {
      season = int.tryParse(found) ?? _roman.indexOf(found) + 2;
    }
  }
  return (season, key.part);
}

const massMigrationPreselectScore = 60.0;

(MManga, double) _selectBestCandidate({
  required Manga manga,
  required List<String?> trackTitles,
  required List<MManga> candidates,
}) {
  final scores = {
    for (final candidate in candidates)
      candidate: scoreMassMigrationCandidate(
        manga: manga,
        trackTitles: trackTitles,
        candidate: candidate,
      ),
  };
  candidates.sort((left, right) => scores[right]!.compareTo(scores[left]!));
  return (candidates.first, scores[candidates.first]!);
}

double scoreMassMigrationCandidate({
  required Manga manga,
  required MManga candidate,
  Iterable<String?> trackTitles = const [],
}) {
  final candidateName = _normalizeTitle(candidate.name);
  if (candidateName.isEmpty) return 0;

  final names = _namesOf(manga, trackTitles);
  var score = 0.0;
  for (final query in names) {
    final normalizedQuery = _normalizeTitle(query);
    if (normalizedQuery.isEmpty) continue;
    final key = showKey(query);
    if (normalizedQuery == candidateName ||
        (key.name.isNotEmpty && key == showKey(candidate.name!))) {
      score = score < 100 ? 100 : score;
      continue;
    }
    if (candidateName.contains(normalizedQuery) ||
        normalizedQuery.contains(candidateName)) {
      final ratio = normalizedQuery.length < candidateName.length
          ? normalizedQuery.length / candidateName.length
          : candidateName.length / normalizedQuery.length;
      score = score < (80 * ratio) ? 80 * ratio : score;
    }
    final tokenScore = _tokenOverlapScore(normalizedQuery, candidateName);
    score = score < tokenScore ? tokenScore : score;
  }

  final sourceAuthor = _normalizeTitle(manga.author);
  final sourceArtist = _normalizeTitle(manga.artist);
  final candidateAuthor = _normalizeTitle(candidate.author);
  final candidateArtist = _normalizeTitle(candidate.artist);
  if (sourceAuthor.isNotEmpty &&
      (sourceAuthor == candidateAuthor || sourceAuthor == candidateArtist)) {
    score += 15;
  }
  if (sourceArtist.isNotEmpty &&
      (sourceArtist == candidateArtist || sourceArtist == candidateAuthor)) {
    score += 10;
  }

  final installment = _installment(candidate.name!);
  if (!names.any((name) => _installment(name) == installment)) {
    score = min(score, massMigrationPreselectScore - 1);
  }
  return score;
}

double _tokenOverlapScore(String left, String right) {
  final leftTokens = left.split(' ').where((token) => token.isNotEmpty).toSet();
  final rightTokens = right
      .split(' ')
      .where((token) => token.isNotEmpty)
      .toSet();
  if (leftTokens.isEmpty || rightTokens.isEmpty) return 0;
  final overlap = leftTokens.intersection(rightTokens).length;
  return (overlap / leftTokens.union(rightTokens).length) * 70;
}

String _normalizeTitle(String? value) =>
    normalizeTitle(value ?? '')
        .replaceAll(RegExp(r'\b(the|a|an)\b'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
