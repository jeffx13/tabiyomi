import 'package:mangayomi/modules/player/lines/lines_panel.dart';
import 'package:mangayomi/modules/player/lines/player_lines.dart';
import 'package:mangayomi/modules/player/widgets/picture_panel.dart';
import 'package:mangayomi/modules/settings/learning/learning_screen.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class LearningPanel extends StatefulWidget {
  const LearningPanel({
    super.key,
    required this.lines,
    required this.delay,
    required this.timing,
  });

  final PlayerLines lines;

  final TextEditingController delay;

  final Widget Function(VoidCallback onBack) timing;

  @override
  State<LearningPanel> createState() => _LearningPanelState();
}

class _LearningPanelState extends State<LearningPanel> {
  bool _all = false, _timing = false;

  @override
  Widget build(BuildContext context) => _timing
      ? widget.timing(() => setState(() => _timing = false))
      : _all
      ? LinesPanel(
          lines: widget.lines,
          delay: widget.delay,
          onTiming: () => setState(() => _timing = true),
          onBack: () => setState(() => _all = false),
        )
      : PicturePanel(
          title: context.l10n.learning,
          children: [
            const VideoLearningRows(),
            ShioriSettingRow(
              title: context.l10n.learning_all_lines,
              arrow: true,
              onTap: () => setState(() => _all = true),
            ),
          ],
        );
}
