import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/modules/library/widgets/library_dialogs.dart';
import 'package:mangayomi/services/local_books/file_scanner.dart'
    show localScanReportStateProvider;
import 'package:mangayomi/services/local_books/local_identity.dart'
    show folderOf;
import 'package:mangayomi/services/sync/storage/book_files.dart';
import 'package:shiori/shiori.dart';

class LocalMissingBanner extends ConsumerWidget {
  const LocalMissingBanner({super.key, required this.manga});

  final Manga manga;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (missing, elsewhere) = ref.watch(
      localScanReportStateProvider.select(
        (report) => (
          report.missingIds.contains(manga.id),
          report.elsewhereIds.contains(manga.id),
        ),
      ),
    );
    final away = ref.watch(
      booksAwayProvider.select((ids) => ids.contains(manga.id)),
    );
    if (!missing && !away) return const SizedBox.shrink();
    final l10n = context.l10n;
    final tokens = context.shiori;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ShioriSpace.s16,
        vertical: ShioriSpace.s8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: ShioriSpace.s8,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: ShioriSpace.s8,
            children: [
              if (away)
                Icon(
                  Symbols.cloud_rounded,
                  size: tokens.scaled(18),
                  color: tokens.color.fgMuted,
                ),
              Expanded(
                child: Text(
                  away
                      ? l10n.book_in_storage
                      : elsewhere
                      ? '${l10n.not_on_this_device}\n'
                            '${l10n.files_elsewhere_advice}'
                      : l10n.local_title_missing(folderOf(manga.link ?? '')),
                  style: tokens.text.meta.copyWith(color: tokens.color.fgMuted),
                ),
              ),
            ],
          ),
          if (manga.favorite == true && missing && !elsewhere && !away)
            ShioriButton.secondary(
              label: l10n.remove_from_library,
              onPressed: () => removeTitle(context, manga),
            ),
        ],
      ),
    );
  }
}
