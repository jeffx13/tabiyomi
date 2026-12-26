import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';

class MassMigrationSourceGroup {
  const MassMigrationSourceGroup({
    required this.sourceName,
    required this.itemType,
    required this.items,
    this.source,
    this.lang,
    this.sourceId,
  });

  final String sourceName;
  final Source? source;
  final String? lang;
  final int? sourceId;
  final ItemType itemType;
  final List<Manga> items;

  int get count => items.length;
}

class MassMigrationSearchResult {
  const MassMigrationSearchResult({
    required this.candidates,
    this.selected,
    this.selectedScore = 0,
    this.usedQuery,
  });

  final List<MManga> candidates;
  final MManga? selected;

  final double selectedScore;
  final String? usedQuery;
}

typedef LeftBehind = ({int marks, int read, bool place});

const nothingLeftBehind = (marks: 0, read: 0, place: false);

class MassMigrationResolvedItem {
  const MassMigrationResolvedItem({
    required this.sourceItem,
    required this.searchResult,
    this.selectedCandidate,
    this.destinationPreview,
    this.errorMessage,
    this.shouldMigrate = false,
    this.destination,
    this.lost = nothingLeftBehind,
  });

  final Source? destination;
  final Manga sourceItem;
  final MassMigrationSearchResult searchResult;
  final MManga? selectedCandidate;
  final MManga? destinationPreview;
  final String? errorMessage;
  final bool shouldMigrate;

  final LeftBehind lost;

  bool get hasMatch => selectedCandidate != null;
  bool get destinationHasChapters =>
      destinationPreview?.chapters?.isNotEmpty ?? false;
  bool get canMigrate =>
      selectedCandidate != null &&
      destinationHasChapters &&
      (errorMessage == null || errorMessage!.isEmpty);

  MassMigrationResolvedItem ticked(bool on) => MassMigrationResolvedItem(
    sourceItem: sourceItem,
    searchResult: searchResult,
    destination: destination,
    selectedCandidate: selectedCandidate,
    destinationPreview: destinationPreview,
    errorMessage: errorMessage,
    lost: lost,
    shouldMigrate: on && canMigrate,
  );
}

List<MassMigrationSourceGroup> buildMassMigrationSourceGroups({
  required ItemType itemType,
  Manga? prioritizedManga,
  List<Manga>? selectedMangas,
}) {
  final libraryItems =
      selectedMangas ?? mangaRepository.getFavoritesByItemType(itemType);

  final grouped = <(String, String?), List<Manga>>{};
  for (final manga in libraryItems) {
    final sourceName = (manga.source ?? '').trim();
    if (sourceName.isEmpty) continue;
    grouped.putIfAbsent((sourceName, manga.lang), () => []).add(manga);
  }

  final groups = grouped.entries.map((entry) {
    final items = [...entry.value]
      ..sort(
        (left, right) => (left.name ?? '').toLowerCase().compareTo(
          (right.name ?? '').toLowerCase(),
        ),
      );
    final first = items.first;
    final source = first.sourceId != null
        ? sourceRepository.getById(first.sourceId!)
        : sourceRepository.findByNameAndLang(first.source, first.lang);
    return MassMigrationSourceGroup(
      sourceName: entry.key.$1,
      source: source,
      lang: first.lang,
      sourceId: first.sourceId,
      itemType: itemType,
      items: items,
    );
  }).toList();

  groups.sort((left, right) {
    final prioritizedSource = prioritizedManga?.source?.trim().toLowerCase();
    final leftPriority = left.sourceName.toLowerCase() == prioritizedSource;
    final rightPriority = right.sourceName.toLowerCase() == prioritizedSource;
    if (leftPriority != rightPriority) {
      return leftPriority ? -1 : 1;
    }
    final nameCompare = left.sourceName.toLowerCase().compareTo(
      right.sourceName.toLowerCase(),
    );
    if (nameCompare != 0) return nameCompare;
    return right.count.compareTo(left.count);
  });

  return groups;
}

List<Source> buildMassMigrationDestinationSources({
  required MassMigrationSourceGroup sourceGroup,
  required bool showNSFW,
}) {
  final sources = sourceRepository
      .getUsableByItemType(sourceGroup.itemType)
      .where(
        (source) =>
            source.sourceCode != null &&
            (showNSFW || !(source.isNsfw ?? false)) &&
            !(source.name == sourceGroup.sourceName &&
                source.lang == sourceGroup.lang),
      )
      .toList();

  sources.sort((left, right) {
    final nameCompare = (left.name ?? '').toLowerCase().compareTo(
      (right.name ?? '').toLowerCase(),
    );
    if (nameCompare != 0) return nameCompare;
    return (left.lang ?? '').toLowerCase().compareTo(
      (right.lang ?? '').toLowerCase(),
    );
  });
  return sources;
}
