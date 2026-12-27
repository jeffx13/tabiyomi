import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/local_books/local_titles.dart';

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

  String nameIn(AppLocalizations l10n) =>
      isOwnFiles(sourceName) ? l10n.own_files : sourceName;

  bool isAt(Source source) => source.name == sourceName && source.lang == lang;

  MassMigrationSourceGroup withOnly(List<Manga> items) =>
      MassMigrationSourceGroup(
        sourceName: sourceName,
        itemType: itemType,
        items: items,
        source: source,
        lang: lang,
        sourceId: sourceId,
      );
}

extension MassMigrationGroups on List<MassMigrationSourceGroup> {
  ItemType get itemType => first.itemType;

  List<Manga> get titles => [for (final group in this) ...group.items];

  MassMigrationSourceGroup of(Manga title) =>
      firstWhere((group) => group.items.contains(title));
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

  Set<String> get links => {
    for (final title in [selectedCandidate, destinationPreview])
      if (title?.link?.trim() case final link? when link.isNotEmpty) link,
  };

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
  required List<MassMigrationSourceGroup> groups,
  required bool showNSFW,
}) {
  final sources = sourceRepository
      .getUsableByItemType(groups.itemType)
      .where(
        (source) =>
            source.sourceCode != null &&
            (showNSFW || !(source.isNsfw ?? false)) &&
            !groups.every((group) => group.isAt(source)),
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
