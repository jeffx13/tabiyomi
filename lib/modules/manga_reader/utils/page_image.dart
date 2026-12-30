import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:mangayomi/services/reader/page_picture.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:material_ui/material_ui.dart';

extension PageImage on UChapDataPreload {
  Future<String?> get getLocalFilePath async {
    if (isTransitionPage) return null;
    if (resolvedFilePath != null) return resolvedFilePath;
    if (localImagePath != null) return localImagePath;
    if (pageUrl != null) {
      final cachedImage = await _getCachedImageFile(pageUrl!.url);
      if (cachedImage != null) {
        return cachedImage.path;
      }
    }
    return null;
  }

  Future<Uint8List?> get getImageBytes async {
    if (await getLocalFilePath case final path?) {
      return File(path).readAsBytes();
    }
    return CustomExtendedNetworkImageProvider.tryDecodeDataUri(
      pageUrl?.url ?? '',
    );
  }

  ImageProvider<Object> getImageProvider(
    WidgetRef ref,
    bool showCloudFlareError,
  ) {
    final data = this;

    if (data.isTransitionPage) {
      return const AssetImage(transparentAsset) as ImageProvider<Object>;
    }

    final isLocale = data.isLocale!;
    return isLocale
        ? FileImage(File(data.localImagePath!))
        : pagePicture(
            data.pageUrl!,
            data.chapter!.manga.value!,
            showCloudFlareError: showCloudFlareError,
            headers: {
              if (ref.context.mounted)
                ...ref.watch(
                  headersProvider(
                    source: data.chapter!.manga.value!.source!,
                    lang: data.chapter!.manga.value!.lang!,
                    sourceId: data.chapter!.manga.value!.sourceId,
                  ),
                ),
            },
          ) as ImageProvider<Object>;
  }
}

Future<File?> _getCachedImageFile(String url) async {
  try {
    return await CustomExtendedNetworkImageProvider.findCachedFile(
      url,
      'cacheimagemanga',
    );
  } catch (error, stack) {
    recordError(
      error,
      stack: stack,
      source: 'page_cache_lookup',
      level: LogLevel.warning,
    );
    return null;
  }
}
