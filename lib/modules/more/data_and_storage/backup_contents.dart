import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_choice.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_encryption.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class BackupContents extends ConsumerWidget {
  const BackupContents({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final signIns = ref.watch(backupSignInsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.backup_contents)),
      body: ListView(
        padding: pageInsets(context),
        children: [
          ShioriSettingsGroup(
            footer: signIns
                ? l10n.backup_keys_locked_note
                : ref.watch(backupEncryptionEnabledProvider)
                ? null
                : l10n.backup_source_accounts_info,
            children: [
              ShioriSwitchRow(
                icon: Symbols.key_rounded,
                title: l10n.backup_keys_and_sign_ins,
                subtitle: l10n.backup_keys_and_sign_ins_info,
                value: signIns,
                onChanged: ref.read(backupSignInsProvider.notifier).set,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
