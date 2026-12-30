import 'dart:typed_data';

import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:mangayomi/services/http/image_download.dart';
import 'package:mangayomi/services/source_workers.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/utils.dart';

typedef GetPicture = Future<Uint8List> Function(FetchPicture fetch);

GetPicture coverFromSource(
  String url, {
  required String source,
  required String lang,
  required int? sourceId,
}) => (fetch) {
  if (sourceRepository.languageOf(lang, source, sourceId) !=
      SourceCodeLanguage.aidoku) {
    return fetch(url);
  }
  return sourceWorkers.getCover(
    source: getSource(lang, source, sourceId, installedOnly: true)!,
    url: url,
    fetch: fetch,
  );
};

GetPicture? pictureOfTitle(String? url, Manga manga) => switch (manga) {
  Manga(isLocalArchive: true) => null,
  Manga(:final source?, :final lang?) when url != null => coverFromSource(
    url,
    source: source,
    lang: lang,
    sourceId: manga.sourceId,
  ),
  _ => null,
};

/// Never send the source's headers to a tracker's site
GetPicture? coverOfTitle(Manga manga) => manga.customCoverFromTracker == null
    ? pictureOfTitle(manga.imageUrl, manga)
    : null;

CustomExtendedNetworkImageProvider fullCover(
  Manga manga, {
  required Map<String, String>? headers,
  int retries = 3,
  Duration? timeLimit,
}) => CustomExtendedNetworkImageProvider(
  toImgUrl(manga.coverUrl),
  headers: headers,
  retries: retries,
  timeLimit: timeLimit,
  fromSource: coverOfTitle(manga),
);
