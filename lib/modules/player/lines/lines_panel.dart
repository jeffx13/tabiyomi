import 'dart:async';

import 'package:mangayomi/modules/player/lines/line_list.dart';
import 'package:mangayomi/modules/player/lines/player_lines.dart';
import 'package:mangayomi/modules/player/widgets/picture_panel.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class LinesPanel extends StatefulWidget {
  const LinesPanel({
    super.key,
    required this.lines,
    required this.delay,
    required this.onTiming,
    required this.onBack,
  });

  final PlayerLines lines;

  final TextEditingController delay;
  final VoidCallback onTiming;
  final VoidCallback onBack;

  @override
  State<LinesPanel> createState() => _LinesPanelState();
}

class _LinesPanelState extends State<LinesPanel> {
  late final _shown = ShownLines(widget.lines, widget.delay);
  final _query = TextEditingController();

  @override
  void dispose() {
    _shown.dispose();
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _shown,
    builder: (context, list) {
      final tokens = context.shiori;
      final got = _shown.got;
      final some = got?.lines.isNotEmpty ?? false;
      final note = linesNote(context, got?.found);
      final listed = _shown.listed;
      return PicturePanel(
        title: context.l10n.learning_all_lines,
        note: listed.isEmpty ? null : '${listed.length}',
        onBack: widget.onBack,
        trailing: listed.isEmpty
            ? null
            : TextButton(
                style: TextButton.styleFrom(foregroundColor: tokens.color.fg),
                onPressed: widget.onTiming,
                child: Text(context.l10n.learning_timing),
              ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (some)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: ShioriSpace.s16,
                  vertical: ShioriSpace.s8,
                ),
                child: ShioriSearchField(
                  hint: context.l10n.learning_search_lines,
                  controller: _query,
                  onChanged: (text) => _shown.query = text,
                  onCleared: () => _shown.query = '',
                ),
              ),
            if (some && note != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: ShioriSpace.s16,
                  vertical: ShioriSpace.s8,
                ),
                child: Text(note, style: tokens.caption),
              ),
            Expanded(child: list!),
          ],
        ),
      );
    },
    child: LineList(
      shown: _shown,
      onTap: (line) => unawaited(
        widget.lines.player.seek(widget.lines.timeInVideo(line.start)),
      ),
    ),
  );
}
