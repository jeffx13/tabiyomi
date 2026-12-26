import 'package:mangayomi/models/manga.dart';

final class SearchTarget {
  const SearchTarget({required this.query, required this.itemType});

  final String query;
  final ItemType itemType;
}

final class TitleNames {
  const TitleNames({this.english, this.native, this.anilistId, this.later});

  final String? english;

  final String? native;

  final int? anilistId;

  final Future<TitleNames>? later;
}

typedef CatalogId = (int syncId, int mediaId);
