import 'dart:async';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/downloads/providers/queued_titles.dart';
import 'package:mangayomi/modules/downloads/widgets/download_queue_list.dart';
import 'package:mangayomi/modules/downloads/widgets/queue_rows.dart';
import 'package:mangayomi/modules/downloads/widgets/words_and_button.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class TitleDownloadsLine extends ConsumerStatefulWidget {
  const TitleDownloadsLine({super.key, required this.manga});

  final Manga manga;

  @override
  ConsumerState<TitleDownloadsLine> createState() => _TitleDownloadsLineState();
}

class _TitleDownloadsLineState extends ConsumerState<TitleDownloadsLine> {
  static const _atFirst = 4;

  static const _more = 50;

  late bool _open = settingsRepository.current.titleDownloadsOpen ?? false;
  int _shown = _atFirst;

  void _turn() {
    setState(() {
      _open = !_open;
      _shown = _atFirst;
    });
    final open = _open;
    unawaited(settingsRepository.update((s) => s.titleDownloadsOpen = open));
  }

  @override
  Widget build(BuildContext context) {
    final title = ref.watch(
      queuedTitlesProvider.select(
        (titles) => titles?.firstWhereOrNull(
          (title) => title.manga.id == widget.manga.id,
        ),
      ),
    );
    return AnimatedSize(
      duration: ShioriMotion.of(context, ShioriMotion.standard),
      alignment: Alignment.topCenter,
      child: title == null
          ? const SizedBox(width: double.infinity)
          : _box(context, title),
    );
  }

  Widget _box(BuildContext context, QueuedTitle title) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final actions = QueuedTitleActions(context, title);
    final failed = actions.failed.length;
    final left = title.downloads.length - _shown;
    final retry = ShioriButton.secondary(
      icon: Symbols.refresh_rounded,
      label: l10n.retry_n(failed),
      onCard: true,
      onPressed: actions.retry,
    );
    final words = TitleStandLines(title, heading: true);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ShioriSpace.s16,
        vertical: ShioriSpace.s4,
      ),
      child: Material(
        color: tokens.color.ink2,
        borderRadius: BorderRadius.circular(ShioriShape.card),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              button: true,
              expanded: _open,
              child: InkWell(
                onTap: _turn,
                onLongPress: () => actions.menu(opens: false),
                onSecondaryTap: () => actions.menu(opens: false),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    ShioriSpace.s12,
                    ShioriSpace.s4,
                    ShioriSpace.s12,
                    ShioriSpace.s4,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: tokens.density.minTarget,
                    ),
                    child: Row(
                      spacing: ShioriSpace.s8,
                      children: [
                        Icon(
                          Symbols.downloading_rounded,
                          color: tokens.color.fgMuted,
                        ),
                        Expanded(
                          child: failed > 0
                              ? WordsAndButton(words: words, button: retry)
                              : words,
                        ),
                        Icon(
                          _open
                              ? Symbols.keyboard_arrow_up_rounded
                              : Symbols.keyboard_arrow_down_rounded,
                          color: tokens.color.fgMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (_open) ...[
              for (final download in title.asListed.take(_shown))
                QueuedChapterRow(
                  key: ValueKey(download.record.id),
                  manga: title.manga,
                  download: download,
                  start: ShioriSpace.s12,
                  end: ShioriSpace.s12,
                ),
              if (left > 0)
                ShowMoreRow(
                  count: min(left, _more),
                  start: ShioriSpace.s12,
                  onTap: () => setState(() => _shown += _more),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  ShioriSpace.s12,
                  ShioriSpace.s4,
                  ShioriSpace.s12,
                  ShioriSpace.s12,
                ),
                child: QueuedTitleButtons(title, onItsPage: true),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
