import 'dart:io';

import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/local_books/folder_rules.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

final _home =
    Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];

String folderPlace(BuildContext context, String path, {String? ours}) {
  final way = isIOS
      ? wayInFiles(
          path,
          phone: context.l10n.on_my_device(deviceWord(context)),
          ours: ours,
        )
      : null;
  if (way == null) return shortLocation(path, home: _home);
  final rtl = Directionality.of(context) == TextDirection.rtl;
  return way.join(rtl ? ' \u200F› ' : ' › ');
}
