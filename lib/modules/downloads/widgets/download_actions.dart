import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

Future<void> askForDownload(
  ProviderContainer container,
  Chapter chapter, {
  bool? useWifi,
}) async {
  try {
    await startDownload(container, chapter, useWifi: useWifi);
  } catch (error, stack) {
    toastError(error, stack: stack, source: 'download');
  }
}

List<ShioriMenuItem> downloadActions(
  BuildContext context,
  Download record,
  Chapter chapter, {
  List<ShioriMenuItem> more = const [],
}) {
  final l10n = context.l10n;
  final container = ProviderScope.containerOf(context, listen: false);
  final state = downloadStateOf(record);
  final wait = state == DownloadState.running ? null : downloadWait.value;
  void start({bool? useWifi}) =>
      unawaited(askForDownload(container, chapter, useWifi: useWifi));
  return [
    if (wait == DownloadWait.wifi)
      ShioriMenuItem(
        label: l10n.download_over_mobile_data,
        icon: Symbols.signal_cellular_alt_rounded,
        onSelected: () => start(useWifi: false),
      )
    else if (wait == null)
      switch (state) {
        DownloadState.waiting || DownloadState.paused => ShioriMenuItem(
          label: l10n.download_now,
          icon: Symbols.download_rounded,
          onSelected: start,
        ),
        _ => ShioriMenuItem(
          label: l10n.retry,
          icon: Symbols.refresh_rounded,
          onSelected: start,
        ),
      },
    ...more,
    ShioriMenuItem(
      label: l10n.cancel_download,
      icon: Symbols.close_rounded,
      destructive: true,
      onSelected: () => unawaited(cancelDownloads([chapter])),
    ),
  ];
}

void showActions(
  BuildContext context,
  String title,
  List<ShioriMenuItem> actions,
) => unawaited(
  showShioriSheet<void>(
    context,
    title: title,
    builder: (sheet) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, action) in actions.indexed)
          ShioriSettingRow(
            icon: action.icon,
            title: action.label,
            destructive: action.destructive,
            arrow: false,
            autofocus: i == 0 && isTv,
            onTap: () {
              Navigator.pop(sheet);
              action.onSelected();
            },
          ),
      ],
    ),
  ),
);
