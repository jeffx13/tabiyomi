import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/player/widgets/over_video.dart';
import 'package:mangayomi/modules/reader_common/widgets/read_next_row.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class SeriesEndCard extends StatelessWidget {
  const SeriesEndCard({
    super.key,
    required this.manga,
    this.locked,
    required this.onOpen,
    required this.onClose,
  });

  final Manga manga;
  final Chapter? locked;
  final ValueChanged<Chapter> onOpen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => switch (locked) {
    null => _next((content) => _card(context, content)),
    final next => _card(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _locked(context, next),
          _next(
            (content) => Padding(
              padding: const EdgeInsets.only(top: ShioriSpace.s24),
              child: content,
            ),
          ),
        ],
      ),
    ),
  };

  Widget _next(Widget Function(Widget content) frame) => ReadNextRow(
    margin: ShioriSpace.s16 + ShioriSpace.s12,
    after: manga,
    onOpen: onOpen,
    frame: frame,
  );

  Widget _locked(BuildContext context, Chapter next) {
    final tokens = context.shiori;
    final (:title, :detail) = lockedNextInWords(context.l10n, manga, next);
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: ShioriSpace.s4,
      children: [
        Icon(
          Symbols.lock_rounded,
          fill: 1,
          size: tokens.scaled(24),
          color: tokens.color.fgMuted,
        ),
        Text(
          title,
          textAlign: TextAlign.center,
          style: tokens.text.section.copyWith(color: tokens.color.fg),
        ),
        Text(detail, textAlign: TextAlign.center, style: tokens.caption),
      ],
    );
  }

  Widget _card(BuildContext context, Widget content) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(ShioriSpace.s16),
      child: OverVideo(
        child: Material(
          color: context.shiori.color.ink1,
          borderRadius: BorderRadius.circular(ShioriShape.card),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              ShioriSpace.s12,
              0,
              ShioriSpace.s12,
              ShioriSpace.s16,
            ),
            child: IntrinsicWidth(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: IconButton(
                      tooltip: context.l10n.close,
                      onPressed: onClose,
                      icon: const Icon(Symbols.close_rounded),
                    ),
                  ),
                  content,
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
