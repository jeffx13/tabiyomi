import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/modules/downloads/downloads_part.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/storage_usage.dart';
import 'package:mangayomi/modules/more/data_and_storage/widgets/library_cleanup_rows.dart';
import 'package:mangayomi/modules/read_aloud/read_aloud.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/file_size.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class StorageSettings extends ConsumerWidget {
  const StorageSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final usage = ref.watch(storageUsageProvider).value;
    void measure() => ref.invalidate(storageUsageProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Usage(usage),
        ShioriSettingRow(
          icon: Symbols.download_rounded,
          title: l10n.downloads,
          subtitle: l10n.downloads_by_title,
          value: usage?.downloads.formattedFileSize(),
          arrow: true,
          onTap: () async {
            await context.push('/downloadQueue', extra: DownloadsPart.kept);
            measure();
          },
        ),
        ShioriSettingRow(
          icon: Symbols.mop_rounded,
          title: l10n.clear_cache,
          subtitle: l10n.clear_cache_subtitle,
          value: usage?.cache.formattedFileSize(),
          arrow: false,
          onTap: () async {
            await clearCache(readingAloud: ref.read(readAloudProvider) != null);
            measure();
            botToast(l10n.cache_cleared);
          },
        ),
        ShioriSettingsGroup(
          title: l10n.delete,
          children: [
            ShioriSettingRow(
              icon: Symbols.delete_sweep_rounded,
              title: l10n.all_downloads,
              subtitle: l10n.all_downloads_subtitle(deviceWord(context)),
              destructive: true,
              onTap: () async {
                final confirmed = await showShioriConfirm(
                  context,
                  title: l10n.delete_all_downloads,
                  message: l10n.delete_all_downloads_message,
                  confirmLabel: l10n.delete,
                  destructive: true,
                );
                if (!confirmed) return;
                await deleteAllDownloads();
                measure();
                botToast(l10n.downloads_deleted, second: 2);
              },
            ),
            const LibraryCleanupRows(),
          ],
        ),
      ],
    );
  }
}

class _Usage extends StatelessWidget {
  const _Usage(this.usage);

  final StorageUsage? usage;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final c = tokens.color;
    final parts = <(String, int)>[
      if (usage case final usage?) ...[
        (l10n.downloads, usage.downloads),
        (usage.ownAreBooks ? l10n.learning_books : l10n.own_files, usage.own),
        (l10n.storage_cache, usage.cache),
        (l10n.library, usage.library),
        (l10n.storage_rest, usage.rest),
      ],
    ];
    final total = parts.fold(0, (sum, part) => sum + part.$2);
    Color shade(int part) => Color.lerp(c.accent, c.ink3, part / 5)!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ShioriSpace.s16,
        ShioriSpace.s24,
        ShioriSpace.s16,
        ShioriSpace.s12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: ShioriSpace.s12,
        children: [
          Text(
            usage == null
                ? l10n.storage_measuring
                : l10n.storage_total(
                    total.formattedFileSize(),
                    deviceWord(context),
                  ),
            style: tokens.text.seriesTitle.copyWith(color: c.fg),
          ),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(ShioriShape.pill),
              child: ColoredBox(
                color: c.ink3,
                child: SizedBox(
                  height: ShioriSpace.s12,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 2,
                    children: [
                      for (final (i, (_, bytes)) in parts.indexed)
                        if (bytes > 0)
                          Expanded(
                            flex: (bytes / total * 1000).ceil(),
                            child: ColoredBox(color: shade(i)),
                          ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Wrap(
            spacing: ShioriSpace.s16,
            runSpacing: ShioriSpace.s4,
            children: [
              for (final (i, (name, bytes)) in parts.indexed)
                MergeSemantics(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: ShioriSpace.s8,
                    children: [
                      Icon(
                        Symbols.circle_rounded,
                        fill: 1,
                        size: tokens.scaled(10),
                        color: shade(i),
                      ),
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            text: name,
                            children: [
                              TextSpan(
                                text: '  ${bytes.formattedFileSize()}',
                                style: tokens.caption,
                              ),
                            ],
                          ),
                          style: tokens.text.meta.copyWith(color: c.fg),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
