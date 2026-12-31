import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/modules/settings/sync/device_sync/join_host.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/sync_providers.dart';
import 'package:mangayomi/services/sync/storage/storage_providers.dart';
import 'package:mangayomi/services/sync/storage/sync_storage.dart';
import 'package:mangayomi/services/sync/sync_transport.dart';
import 'package:mangayomi/services/sync_server.dart';
import 'package:mangayomi/services/sync_host/sync_host_controller.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

Future<void> useStorage(
  ProviderContainer container,
  String kind,
  String address,
) async {
  final prefs = container.read(synchingProvider(syncId: 1));
  if (prefs.storage == kind && prefs.server == address) {
    container.invalidate(syncStorageProvider);
    return;
  }
  final synching = container.read(synchingProvider(syncId: 1).notifier);
  // Run alone, an older sync would save over the new start
  await container.read(syncServerProvider(syncId: 1).notifier).alone(() async {
    await (await container.read(syncStorageStoreProvider.future)).clear();
    await synching.useStorage(kind, address);
  });
  container.invalidate(syncStorageProvider);
}

Future<void> connectStorage(
  BuildContext context,
  WidgetRef ref, {
  required String kind,
  required Future<void> Function(Future<void> Function()? onWorks) connect,
  required ValueChanged<bool> onBusy,
  required ValueChanged<String?> onError,
}) async {
  final l10n = context.l10n;
  final prefs = ref.read(synchingProvider(syncId: 1));
  final hosting = prefs.hostEnabled;
  if (hosting) {
    final stop = await showShioriConfirm(
      context,
      title: l10n.device_sync_stop_host_title,
      message: l10n.device_sync_stop_host_message,
      confirmLabel: l10n.stop_hosting,
      destructive: true,
    );
    if (!stop || !context.mounted) return;
  } else if (prefs.storage != kind) {
    if (!await confirmSyncTargetChange(context, prefs) || !context.mounted) {
      return;
    }
  }
  final host = ref.read(syncHostControllerProvider.notifier);
  final synching = ref.read(synchingProvider(syncId: 1).notifier);
  final server = ref.read(syncServerProvider(syncId: 1).notifier);
  onBusy(true);
  onError(null);
  try {
    await connect(
      hosting
          ? () async {
              await host.stop();
              await synching.setHostEnabled(false);
            }
          : null,
    );
    // ignore: use_build_context_synchronously
    await firstSync(context, server, l10n);
    if (context.mounted) context.pop();
  } catch (error, stack) {
    if (error is! SyncHostUnreachable && error is! StorageRefused) {
      recordError(error, stack: stack, source: 'sync');
    }
    final message = switch (error) {
      SyncHostUnreachable() =>
        '${l10n.storage_away}. ${l10n.storage_away_help}',
      StorageRefused() => storageProblemText(l10n, error.problem.name),
      _ => errorToastMessage(error, maxLength: 160),
    };
    if (context.mounted) {
      onError(message);
    } else if (error case StorageRefused(problem: StorageProblem.notSignedIn)) {
    } else {
      botToast(message, second: 5);
    }
  } finally {
    if (context.mounted) onBusy(false);
  }
}
