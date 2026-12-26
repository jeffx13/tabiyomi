import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/widgets/entry_badge_chip.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:shiori/shiori.dart';

const inLibraryVeil = ShioriScrim.onImage;

class InLibraryBadge extends StatelessWidget {
  const InLibraryBadge({super.key});

  @override
  Widget build(BuildContext context) => EntryBadgeChip(
    label: context.l10n.in_library,
    tone: context.shiori.color.unread,
  );
}
