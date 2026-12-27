import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/main_view/nav_destinations.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class OnboardingKinds extends StatelessWidget {
  const OnboardingKinds({super.key, required this.chosen, required this.onTap});

  final Set<ItemType> chosen;
  final ValueChanged<ItemType> onTap;

  @override
  Widget build(BuildContext context) => Row(
    spacing: ShioriSpace.s12,
    children: [
      for (final type in ItemType.values)
        Expanded(
          child: _Kind(
            type: type,
            chosen: chosen.contains(type),
            onTap: () => onTap(type),
          ),
        ),
    ],
  );
}

class _Kind extends StatelessWidget {
  const _Kind({required this.type, required this.chosen, required this.onTap});

  final ItemType type;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    final place = NavDestination.of(libraryRouteFor(type));
    return Semantics(
      button: true,
      selected: chosen,
      child: Material(
        color: chosen ? c.chosen : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ShioriShape.card),
          side: chosen ? BorderSide.none : BorderSide(color: c.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: ShioriSpace.s4,
                  vertical: ShioriSpace.s16,
                ),
                child: Column(
                  spacing: ShioriSpace.s8,
                  children: [
                    Icon(
                      place.symbol,
                      size: 32,
                      fill: chosen ? 1 : 0,
                      color: chosen ? c.fg : c.fgMuted,
                    ),
                    Text(
                      place.label(context.l10n),
                      textAlign: TextAlign.center,
                      style: tokens.text.row.copyWith(
                        color: chosen ? c.fg : c.fgMuted,
                        fontWeight: chosen ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              if (chosen)
                PositionedDirectional(
                  top: ShioriSpace.s8,
                  end: ShioriSpace.s8,
                  child: Icon(
                    Symbols.check_circle_rounded,
                    fill: 1,
                    size: 20,
                    color: c.accentInk,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
