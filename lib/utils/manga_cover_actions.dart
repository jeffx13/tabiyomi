import 'dart:isolate';
import 'dart:math' show max, min, sqrt;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/repositories/manga_repository.dart';

const _smallCover = 300000, _largestCover = 5000000, _mostPixels = 8000000;

extension CoverBytes on Uint8List {
  /// Covers are stored in the database, so shrink large ones
  Future<Uint8List?> fitCover() async {
    if (lengthInBytes < _smallCover) return this;
    final small = await _smaller();
    if (small != null && small.lengthInBytes < lengthInBytes) return small;
    return lengthInBytes < _largestCover ? this : small;
  }

  Future<Uint8List?> _smaller() async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(this);
      final image = await ui.ImageDescriptor.encoded(buffer);
      final (wide, high) = (image.width, image.height);
      final scale = min(
        max(1000 / wide, 1500 / high),
        min(1.0, sqrt(_mostPixels / (wide * high))),
      );
      final codec = await image.instantiateCodec(
        targetWidth: (wide * scale).ceil(),
        targetHeight: (high * scale).ceil(),
      );
      final moves = codec.frameCount > 1 && lengthInBytes < _largestCover;
      final frame = moves ? null : (await codec.getNextFrame()).image;
      final (width, height) = (frame?.width ?? 0, frame?.height ?? 0);
      final pixels = await frame?.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      frame?.dispose();
      codec.dispose();
      image.dispose();
      buffer.dispose();
      return pixels == null ? null : await _jpeg(pixels, width, height);
    } catch (_) {
      return null;
    }
  }
}

/// Top-level so the isolate closure captures only the pixels
Future<Uint8List> _jpeg(ByteData pixels, int width, int height) =>
    Isolate.run(() {
      final rgba = pixels.buffer.asUint8List();
      // JPEG has no transparency, blend with white
      for (var i = 0; i < rgba.length; i += 4) {
        final alpha = rgba[i + 3];
        if (alpha == 255) continue;
        for (var c = i; c < i + 3; c++) {
          rgba[c] = 255 - (255 - rgba[c]) * alpha ~/ 255;
        }
      }
      return img.encodeJpg(
        img.Image.fromBytes(
          width: width,
          height: height,
          bytes: rgba.buffer,
          numChannels: 4,
        ),
        quality: 85,
      );
    });

Future<bool> confirmUseAsMangaCover(BuildContext context) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (context) => ShioriDialog(
      title: context.l10n.use_this_as_cover_art,
      actions: [
        ShioriButton.quiet(
          label: context.l10n.cancel,
          onPressed: () => Navigator.pop(context, false),
        ),
        ShioriButton(
          label: context.l10n.ok,
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    ),
  );
  return res ?? false;
}

Future<void> applyMangaCover(
  BuildContext context,
  Manga manga,
  Uint8List? bytes,
) async {
  if (bytes == null) return;
  final cover = await bytes.fitCover();
  if (cover == null) {
    final size = (bytes.lengthInBytes / 1000000).toStringAsFixed(1);
    botToast(localizedMessage((l10n) => l10n.cover_too_large(size)));
    return;
  }
  await mangaRepository.setCover(manga.id!, image: cover);
  if (context.mounted) botToast(context.l10n.cover_updated, second: 3);
}
