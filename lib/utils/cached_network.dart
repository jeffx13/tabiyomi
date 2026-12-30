import 'dart:async';
import 'dart:typed_data';

import 'package:extended_image_library/extended_image_library.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/cover_picture.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/retry_when_online.dart';

const coverDecodeWidth = 512;

const lineCoverDecodeWidth = 160;

ImageProvider coverProvider(
  String url, {
  Map<String, String>? headers,
  GetPicture? fromSource,
  Duration? cacheMaxAge,
  bool line = false,
}) => ExtendedResizeImage(
  CustomExtendedNetworkImageProvider(
    url,
    headers: headers,
    fromSource: fromSource,
    cacheMaxAge: cacheMaxAge,
    timeLimit: _imageTimeLimit,
  ),
  width: line ? lineCoverDecodeWidth : coverDecodeWidth,
  maxBytes: null,
  policy: ResizeImagePolicy.fit,
);

ImageProvider resolveCoverImage(
  Manga entry,
  WidgetRef ref, {
  Duration? cacheMaxAge,
  bool line = false,
}) {
  if (entry.customCoverImage != null) {
    return customCoverThumbnail(entry, line: line);
  }
  return coverProvider(
    toImgUrl(entry.coverUrl),
    headers: _headersOf(entry, ref),
    fromSource: coverOfTitle(entry),
    cacheMaxAge: cacheMaxAge,
    line: line,
  );
}

ImageProvider sourcePicture(String url, Manga manga, WidgetRef ref) =>
    coverProvider(
      toImgUrl(url),
      headers: _headersOf(manga, ref),
      fromSource: pictureOfTitle(url, manga),
    );

Map<String, String>? _headersOf(Manga manga, WidgetRef ref) => switch (manga) {
  Manga(isLocalArchive: true) => null,
  Manga(:final source?, :final lang?) => ref.watch(
    headersProvider(source: source, lang: lang, sourceId: manga.sourceId),
  ),
  _ => null,
};

ImageProvider listedCover(
  MManga title,
  Source source,
  WidgetRef ref, {
  Duration? cacheMaxAge,
}) {
  final url = title.imageUrl ?? '';
  return coverProvider(
    toImgUrl(url),
    headers: ref.watch(
      headersProvider(
        source: source.name!,
        lang: source.lang!,
        sourceId: source.id,
      ),
    ),
    fromSource: coverFromSource(
      url,
      source: source.name!,
      lang: source.lang!,
      sourceId: source.id,
    ),
    cacheMaxAge: cacheMaxAge,
  );
}

ImageProvider unresized(ImageProvider cover) => switch (cover) {
  ExtendedResizeImage(:final imageProvider) ||
  ResizeImage(:final imageProvider) => imageProvider,
  _ => cover,
};

/// A resizing provider can't be resized again
ImageProvider coverColors(ImageProvider cover) =>
    ResizeImage(unresized(cover), width: 6);

/// Each read returns new bytes, which would be decoded again
final _customCovers = <(int, int), (int, ImageProvider)>{};

ImageProvider customCoverThumbnail(Manga entry, {bool line = false}) {
  final bytes = entry.customCoverImage!;
  final width = line ? lineCoverDecodeWidth : coverDecodeWidth;
  final key = (entry.id ?? -1, width);
  final cached = _customCovers[key];
  if (cached != null && cached.$1 == bytes.length) return cached.$2;
  final provider = ResizeImage(
    MemoryImage(bytes as Uint8List),
    width: width,
    policy: ResizeImagePolicy.fit,
  );
  _customCovers[key] = (bytes.length, provider);
  return provider;
}

Future<void> askImageAgain(ImageProvider image) async {
  if (image case ExtendedResizeImage(
    imageProvider: final CustomExtendedNetworkImageProvider network,
  )) {
    network.forgive();
  }
  await image.evict();
}

class MissingCover extends StatelessWidget {
  const MissingCover({super.key});

  @override
  Widget build(BuildContext context) => Icon(
    Symbols.image_rounded,
    color: context.shiori.color.fgMuted,
    size: context.shiori.scaled(24),
  );
}

const _imageTimeLimit = Duration(seconds: 20);

Widget cachedNetworkImage({
  required String imageUrl,
  required double? width,
  required double? height,
  required BoxFit fit,
  Widget errorWidget = const MissingCover(),
}) => RetriedCover(
  coverProvider(imageUrl),
  width: width,
  height: height,
  fit: fit,
  failed: errorWidget,
  keepsLast: false,
);

class RetriedCover extends StatefulWidget {
  const RetriedCover(
    this.image, {
    super.key,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.failed,
    this.keepsLast = true,
    this.excludeFromSemantics = false,
  });

  final ImageProvider image;
  final double? width, height;
  final BoxFit fit;

  final Widget? failed;

  final bool keepsLast;
  final bool excludeFromSemantics;

  @override
  State<RetriedCover> createState() => _RetriedCoverState();
}

class _RetriedCoverState extends State<RetriedCover> {
  int _again = 0;

  Future<void> _ask() async {
    await askImageAgain(widget.image);
    if (mounted) setState(() => _again++);
  }

  @override
  Widget build(BuildContext context) => Image(
    key: ValueKey(_again),
    image: widget.image,
    width: widget.width,
    height: widget.height,
    fit: widget.fit,
    gaplessPlayback: widget.keepsLast,
    excludeFromSemantics: widget.excludeFromSemantics,
    errorBuilder: (_, _, _) => RetryWhenOnline(
      onRetry: _ask,
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: widget.failed,
      ),
    ),
  );
}
