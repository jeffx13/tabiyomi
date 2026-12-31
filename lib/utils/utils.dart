import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_repository.dart';

Source? sourceOf(Manga manga, {bool installedOnly = true}) => getSource(
  manga.lang ?? '',
  manga.source ?? '',
  manga.sourceId,
  itemType: manga.itemType,
  installedOnly: installedOnly,
);

Source? getSource(
  String lang,
  String name,
  int? sourceId, {
  ItemType? itemType,
  bool installedOnly = false,
}) {
  try {
    return sourceRepository.findWithCode(
      lang,
      name,
      sourceId,
      itemType: itemType,
      installedOnly: installedOnly,
    );
  } catch (_) {
    return null;
  }
}
