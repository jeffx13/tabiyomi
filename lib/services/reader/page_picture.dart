import 'dart:typed_data';

import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:mangayomi/services/http/image_download.dart';
import 'package:mangayomi/services/source_workers.dart';
import 'package:mangayomi/utils/utils.dart';

CustomExtendedNetworkImageProvider pagePicture(
  PageUrl page,
  Manga manga, {
  required Map<String, String> headers,
  bool cache = true,
  bool showCloudFlareError = false,
}) => CustomExtendedNetworkImageProvider(
  page.url.trim(),
  cache: cache,
  cacheMaxAge: const Duration(days: 7),
  stallLimit: const Duration(seconds: 30),
  showCloudFlareError: showCloudFlareError,
  isPage: true,
  imageCacheFolderName: 'cacheimagemanga',
  headers: {...headers, ...?page.headers},
  fromSource: page.forSource == null
      ? null
      : (fetch) => _fromSource(page, manga, fetch),
);

Future<Uint8List> _fromSource(PageUrl page, Manga manga, FetchPicture fetch) {
  final source = getSource(
    manga.lang!,
    manga.source!,
    manga.sourceId,
    installedOnly: true,
  );
  if (source == null) throw const SourceNotInstalled();
  return sourceWorkers.getPicture(source: source, page: page, fetch: fetch);
}
