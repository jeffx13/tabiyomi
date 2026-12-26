import 'package:collection/collection.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/extension_install.dart';

class SourcelessGroup {
  SourcelessGroup(this.titles);

  final List<Manga> titles;

  String get source => titles.first.source!;
  String get lang => titles.first.lang ?? '';
  ItemType get itemType => titles.first.itemType;
  int? get sourceId => titles.first.sourceId;

  Source? offer;
}

bool lacksSource(Manga manga) {
  final source = manga.source ?? '';
  return !(manga.isLocalArchive ?? false) &&
      source.isNotEmpty &&
      source != 'local' &&
      !sourceRepository.hasSourceOf(manga);
}

List<Source> _offeredSources(ItemType itemType) => [
  for (final s in sourceRepository.getByItemType(itemType))
    if (!(s.isAdded ?? false) && sourceRunsHere(s)) s,
];

Source? _offerAmong(
  List<Source> offered,
  int? sourceId,
  String name,
  String? lang,
) =>
    offered.firstWhereOrNull((s) => s.id == sourceId) ??
    offered.firstWhereOrNull(
      (s) => s.name?.toLowerCase() == name.toLowerCase() && s.lang == lang,
    );

Source? offeredSourceOf(Manga manga) => _offerAmong(
  _offeredSources(manga.itemType),
  manga.sourceId,
  manga.source ?? '',
  manga.lang,
);

typedef MissingSource = ({Source source, List<Manga> titles});

List<MissingSource> missingSources([List<SourcelessGroup>? groups]) {
  final found = <int?, MissingSource>{};
  for (final group in groups ?? sourcelessGroups()) {
    final offer = group.offer;
    if (offer == null) continue;
    (found[offer.id] ??= (
      source: offer,
      titles: [],
    )).titles.addAll(group.titles);
  }
  return found.values.sorted((a, b) => b.titles.length - a.titles.length);
}

Future<List<(Source, Object, StackTrace)>> installSources(
  List<Source> sources, {
  required String androidProxyServer,
  void Function(int place)? onStart,
}) async {
  final failed = <(Source, Object, StackTrace)>[];
  for (final (place, source) in sources.indexed) {
    onStart?.call(place);
    try {
      await updateSource(
        source,
        androidProxyServer,
        source.repo,
        source.itemType,
      );
    } catch (e, stack) {
      failed.add((source, e, stack));
    }
  }
  return failed;
}

List<SourcelessGroup> sourcelessGroups() {
  final lacking = <(ItemType, int?, String, String?, bool), bool>{};
  final titles = mangaRepository.getFavorites().where(
    (manga) => lacking.putIfAbsent((
      manga.itemType,
      manga.sourceId,
      manga.source ?? '',
      manga.lang,
      manga.isLocalArchive ?? false,
    ), () => lacksSource(manga)),
  );
  final groups = [
    for (final list in groupBy(
      titles,
      (m) => (m.itemType, m.source!.toLowerCase(), m.lang),
    ).values)
      SourcelessGroup(list.sortedBy((m) => (m.name ?? '').toLowerCase())),
  ];
  final offered = <ItemType, List<Source>>{};
  for (final group in groups) {
    group.offer = _offerAmong(
      offered.putIfAbsent(
        group.itemType,
        () => _offeredSources(group.itemType),
      ),
      group.sourceId,
      group.source,
      group.lang,
    );
  }
  return groups.sorted(
    (a, b) => b.titles.length != a.titles.length
        ? b.titles.length - a.titles.length
        : a.source.toLowerCase().compareTo(b.source.toLowerCase()),
  );
}
