import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

typedef LeftTitle = ({
  String name,
  String why,
  String? actionLabel,
  VoidCallback? onAction,
  bool busy,
});

class MassMigrationSummaryPhase extends StatelessWidget {
  const MassMigrationSummaryPhase({
    super.key,
    required this.moved,
    required this.total,
    required this.to,
    required this.lost,
    required this.left,
    required this.onExit,
  });

  final int moved;
  final int total;

  final String to;

  final List<String> lost;
  final List<LeftTitle> left;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: ShioriSpace.s24),
              itemCount: left.length + 1,
              itemBuilder: (context, i) => i == 0
                  ? _head(context)
                  : _LeftRow(key: ValueKey(i), title: left[i - 1]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(ShioriSpace.s16),
            child: ShioriButton(
              expand: true,
              onPressed: onExit,
              label: context.l10n.mass_migration_exit,
            ),
          ),
        ],
      ),
    );
  }

  Widget _head(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final c = tokens.color;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
      child: Column(
        children: [
          Icon(
            moved > 0 ? Symbols.check_circle_rounded : Symbols.info_rounded,
            size: tokens.scaled(48),
            color: moved > 0 ? c.completed.foreground : c.fgMuted,
          ),
          const SizedBox(height: ShioriSpace.s16),
          Semantics(
            header: true,
            child: Text(
              moved == 0 || moved == total
                  ? l10n.titles_moved(moved, to)
                  : l10n.titles_moved_of(moved, total, to),
              textAlign: TextAlign.center,
              style: tokens.text.section.copyWith(color: c.fg),
            ),
          ),
          if (moved > 0) ...[
            const SizedBox(height: ShioriSpace.s8),
            Text(
              lost.isEmpty ? l10n.progress_came_along : lost.join('\n'),
              textAlign: TextAlign.center,
              style: tokens.text.body.copyWith(color: c.fgMuted),
            ),
          ],
          if (left.isNotEmpty)
            ShioriSectionHeader(
              overline: true,
              title: l10n.still_at_old_source,
              padding: const EdgeInsets.only(
                top: ShioriSpace.s32,
                bottom: ShioriSpace.s8,
              ),
            ),
        ],
      ),
    );
  }
}

class _LeftRow extends StatelessWidget {
  const _LeftRow({super.key, required this.title});

  final LeftTitle title;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final (:name, :why, :actionLabel, :onAction, :busy) = title;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ShioriSpace.s16,
        vertical: ShioriSpace.s8,
      ),
      child: Row(
        spacing: ShioriSpace.s16,
        children: [
          Icon(
            Symbols.error_outline_rounded,
            size: tokens.scaled(20),
            color: tokens.color.fgMuted,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: tokens.text.row),
                Text(why, style: tokens.caption),
              ],
            ),
          ),
          if (busy)
            SizedBox.square(
              dimension: tokens.scaled(18),
              child: const CircularProgressIndicator(strokeWidth: 2),
            )
          else if (actionLabel != null)
            ShioriButton(
              variant: ShioriButtonVariant.secondary,
              dense: true,
              label: actionLabel,
              onPressed: onAction,
            ),
        ],
      ),
    );
  }
}
