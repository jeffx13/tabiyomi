import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/share.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:shiori/shiori.dart';

const _channel = MethodChannel('com.kodjodevf.mangayomi.photos');

Future<void> savePicture(Uint8List bytes, String name) async {
  final said = await (isIOS ? _toPhotos(bytes) : _toFolder(bytes, name));
  botToast(
    localizedMessage(said ?? (l10n) => l10n.picture_not_saved),
    second: 3,
    tone: said == null ? ShioriToastTone.error : ShioriToastTone.info,
  );
}

Future<void> sharePicture(
  BuildContext context,
  Uint8List bytes,
  String name,
) async {
  final file = _fileName(name, bytes);
  final box = context.findRenderObject() as RenderBox?;
  await shareOrCopy(
    ShareParams(
      files: [
        XFile.fromData(
          bytes,
          mimeType: mimeTypeForImageExtension(p.extension(file)),
        ),
      ],
      // XFile.fromData drops the file name
      fileNameOverrides: [file],
      sharePositionOrigin: box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size,
    ),
    fallbackName: file,
  );
}

String _fileName(String name, Uint8List bytes) =>
    '${name.replaceForbiddenCharacters('_')}'
    '${detectImageExtension(bytes)}';

typedef _Said = String Function(AppLocalizations l10n);

Future<_Said?> _toPhotos(Uint8List bytes) async {
  try {
    return switch (await _channel.invokeMethod<String>('save', bytes)) {
      'saved' => (AppLocalizations l10n) => l10n.picture_saved_to_photos,
      'denied' => (AppLocalizations l10n) => l10n.photos_access_denied,
      _ => null,
    };
  } catch (_) {
    return null;
  }
}

Future<_Said?> _toFolder(Uint8List bytes, String name) async {
  try {
    final folder = (await StorageProvider().getGalleryDirectory())!;
    await File(p.join(folder.path, _fileName(name, bytes)))
        .writeAsBytes(bytes, flush: true);
    return (AppLocalizations l10n) => l10n.picture_saved;
  } catch (_) {
    return null;
  }
}
