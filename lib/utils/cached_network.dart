import 'dart:async';
import 'dart:typed_data';

import 'package:extended_image/extended_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/retry_when_online.dart';

const coverDecodeWidth = 512;

const lineCoverDecodeWidth = 160;

ImageProvider coverProvider(
  String url, {
  Map<String, String>? headers,
  Duration? cacheMaxAge,
  bool line = false,
}) => ExtendedResizeImage(
  CustomExtendedNetworkImageProvider(
    url,
    headers: headers,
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
  bool line = false,
}) {
  if (entry.customCoverImage != null) {
    return customCoverThumbnail(entry, line: line);
  }
  final hasSource =
      !(entry.isLocalArchive ?? false) &&
      entry.source != null &&
      entry.lang != null;
  return coverProvider(
    toImgUrl(entry.customCoverFromTracker ?? entry.imageUrl ?? ''),
    headers: hasSource
        ? ref.watch(
            headersProvider(
              source: entry.source!,
              lang: entry.lang!,
              sourceId: entry.sourceId,
            ),
          )
        : null,
    line: line,
  );
}

ImageProvider coverColors(ImageProvider cover) => ResizeImage(switch (cover) {
  ExtendedResizeImage(:final imageProvider) ||
  ResizeImage(:final imageProvider) => imageProvider,
  _ => cover,
}, width: 6);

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
  Map<String, String>? headers,
  required String imageUrl,
  required double? width,
  required double? height,
  required BoxFit? fit,
  AlignmentGeometry? alignment,
  bool useCustomNetworkImage = true,
  Widget errorWidget = const MissingCover(),
}) {
  return ExtendedImage(
    image: ExtendedResizeImage(
      useCustomNetworkImage
          ? CustomExtendedNetworkImageProvider(
              imageUrl,
              headers: headers,
              timeLimit: _imageTimeLimit,
            )
          : ExtendedNetworkImageProvider(imageUrl, headers: headers),
      width: coverDecodeWidth,
      maxBytes: null,
      policy: ResizeImagePolicy.fit,
    ),
    width: width,
    height: height,
    fit: fit,
    filterQuality: FilterQuality.medium,
    mode: ExtendedImageMode.none,
    handleLoadingProgress: true,
    loadStateChanged: (state) {
      if (state.extendedImageLoadState == LoadState.failed) {
        return RetryWhenOnline(
          onRetry: () {
            if (state.imageProvider case final ExtendedResizeImage image) {
              unawaited(askImageAgain(image).then((_) => state.reLoadImage()));
            } else {
              state.reLoadImage();
            }
          },
          child: errorWidget,
        );
      }
      return null;
    },
  );
}

class RetriedCover extends StatefulWidget {
  const RetriedCover(
    this.image, {
    super.key,
    this.width,
    this.height,
    this.excludeFromSemantics = false,
  });

  final ImageProvider image;
  final double? width, height;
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
    fit: BoxFit.cover,
    gaplessPlayback: true,
    excludeFromSemantics: widget.excludeFromSemantics,
    errorBuilder: (_, _, _) => RetryWhenOnline(
      onRetry: _ask,
      child: SizedBox(width: widget.width, height: widget.height),
    ),
  );
}
