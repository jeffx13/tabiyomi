import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/manga_reader/utils/page_image.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/utils/manga_cover_actions.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/modules/widgets/image_actions_sheet.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/saved_photos.dart';

class ImageActionsDialog {
  static Future<void> show({
    required BuildContext context,
    required UChapDataPreload data,
    required Manga manga,
    required bool translating,
    required VoidCallback onTranslate,
    required VoidCallback onLoadAgain,
  }) async {
    final picture = data.isTransitionPage
        ? null
        : await _pictureOf(context, data, manga, say: false);
    if (data.isTransitionPage || !context.mounted) return;
    await showShioriSheet<void>(
      context,
      builder: (context) {
        Widget row(IconData icon, String label, VoidCallback act) => ListTile(
          leading: Icon(icon, color: context.shiori.color.accentInk),
          title: Text(label),
          onTap: () {
            Navigator.pop(context);
            act();
          },
        );
        final rows = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            row(
              Symbols.translate_rounded,
              translating
                  ? context.l10n.reader_show_original
                  : context.l10n.reader_translate_page,
              onTranslate,
            ),
            row(
              Symbols.refresh_rounded,
              context.l10n.reader_load_page_again,
              onLoadAgain,
            ),
          ],
        );
        return picture == null
            ? SafeArea(top: false, child: rows)
            : _ImageActionsSheet(
                imageBytes: picture.bytes,
                manga: manga,
                fileName: picture.name,
                footer: rows,
              );
      },
    );
  }

  static Future<void> save(
    BuildContext context,
    UChapDataPreload data,
    Manga manga,
  ) async {
    final picture = await _pictureOf(context, data, manga);
    if (picture == null) return;
    await savePicture(picture.bytes, picture.name);
  }

  static Future<void> share(
    BuildContext context,
    UChapDataPreload data,
    Manga manga,
  ) async {
    final picture = await _pictureOf(context, data, manga);
    if (picture == null || !context.mounted) return;
    await sharePicture(context, picture.bytes, picture.name);
  }

  static Future<({Uint8List bytes, String name})?> _pictureOf(
    BuildContext context,
    UChapDataPreload data,
    Manga manga, {
    bool say = true,
  }) async {
    Uint8List? imageBytes;
    try {
      imageBytes = await data.getImageBytes;
    } on FileSystemException catch (_) {}
    if (!context.mounted) return null;
    if (imageBytes == null) {
      if (say) botToast(context.l10n.picture_not_available, second: 3);
      return null;
    }

    final chapterName = data.chapter?.name ?? '';
    final pageNumber = (data.index ?? 0) + 1;
    return (
      bytes: imageBytes,
      name: '${manga.name} $chapterName - $pageNumber',
    );
  }
}

class _ImageActionsSheet extends StatelessWidget {
  final Uint8List imageBytes;
  final Manga manga;
  final String fileName;
  final Widget footer;

  const _ImageActionsSheet({
    required this.imageBytes,
    required this.manga,
    required this.fileName,
    required this.footer,
  });

  @override
  Widget build(BuildContext context) {
    return ImageActionsSheet(
      onSetCover: _setAsCover,
      onShare: (context) => sharePicture(context, imageBytes, fileName),
      onSave: (_) => savePicture(imageBytes, fileName),
      footer: footer,
    );
  }

  Future<void> _setAsCover(BuildContext context) async {
    final confirmed = await confirmUseAsMangaCover(context);
    if (!confirmed || !context.mounted) return;
    await applyMangaCover(context, manga, imageBytes);
    if (context.mounted) Navigator.pop(context);
  }
}
