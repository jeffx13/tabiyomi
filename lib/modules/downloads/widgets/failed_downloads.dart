import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/modules/downloads/providers/queued_titles.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/modules/downloads/widgets/words_and_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class FailedDownloads extends StatelessWidget {
  const FailedDownloads(this.titles, {super.key});

  final List<QueuedTitle> titles;

  @override
  Widget build(BuildContext context) {
    final failed = {
      for (final kind in ItemType.values)
        kind: [
          for (final title in titles)
            if (title.manga.itemType == kind)
              ...title.downloads.where((d) => hasFailed(d.record)),
        ],
    }..removeWhere((_, downloads) => downloads.isEmpty);
    if (failed.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final tokens = context.shiori;
    final (:background, :foreground) = (
      background: tokens.color.error.background,
      foreground: tokens.color.error.foreground,
    );
    final all = [...failed.values.flattened];
    final causes = groupBy(all, (d) => d.record.error ?? l10n.download_failed)
        .entries
        .sortedBy<num>((cause) => -cause.value.length)
        .map((cause) => '${cause.key} (${cause.value.length})')
        .join(' · ');
    final container = ProviderScope.containerOf(context, listen: false);
    void retry(List<QueuedChapter> downloads) =>
        unawaited(askAgain(container, [for (final d in downloads) d.chapter]));
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ShioriSpace.s16,
        ShioriSpace.s8,
        ShioriSpace.s16,
        ShioriSpace.s8,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(ShioriShape.card),
        ),
        child: Padding(
          padding: const EdgeInsets.all(ShioriSpace.s12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: ShioriSpace.s8,
            children: [
              WordsAndButton(
                words: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      l10n.n_failed(all.length),
                      style: tokens.text.row.copyWith(
                        color: foreground,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      causes,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: tokens.text.meta.copyWith(color: foreground),
                    ),
                  ],
                ),
                button: ShioriButton(
                  icon: Symbols.refresh_rounded,
                  label: l10n.retry_all,
                  onPressed: () => retry(all),
                ),
              ),
              if (failed.length > 1)
                Wrap(
                  spacing: ShioriSpace.s8,
                  runSpacing: ShioriSpace.s8,
                  children: [
                    for (final MapEntry(key: kind, value: downloads)
                        in failed.entries)
                      ShioriButton.secondary(
                        icon: Symbols.refresh_rounded,
                        label:
                            '${kind.localizedMany(l10n)} · ${downloads.length}',
                        onPressed: () => retry(downloads),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
