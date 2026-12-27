import 'package:mangayomi/modules/reader_common/widgets/page_color_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class NovelSettingSection extends StatelessWidget {
  final String title;
  final Widget child;
  final bool inset;

  const NovelSettingSection({
    super.key,
    required this.title,
    required this.child,
    this.inset = true,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            ShioriSpace.s16,
            ShioriSpace.s16,
            ShioriSpace.s16,
            ShioriSpace.s8,
          ),
          child: ShioriGroupLabel(title, maxLines: 2),
        ),
        if (inset)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
            child: child,
          )
        else
          child,
      ],
    );
  }
}

class NovelThemeButton extends StatelessWidget {
  final String backgroundColor;
  final String textColor;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const NovelThemeButton({
    super.key,
    required this.backgroundColor,
    required this.textColor,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primaryColor = context.shiori.color.accent;
    final bg = parsePageColor(backgroundColor);
    final txt = parsePageColor(textColor);
    return AnimatedContainer(
      duration: ShioriMotion.standard,
      height: MediaQuery.textScalerOf(context).scale(52),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(ShioriShape.card),
        border: Border.all(
          color: isSelected ? primaryColor : context.shiori.color.hairline,
          width: isSelected ? 2 : 1,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(ShioriShape.card),
          child: Stack(
            children: [
              Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Aa',
                      style: TextStyle(
                        color: txt,
                        fontSize: context.shiori.text.body.fontSize,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: txt.withValues(alpha: 0.9),
                          fontSize: context.shiori.text.badge.fontSize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (isSelected)
                Positioned(
                  top: 3,
                  right: 3,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: primaryColor,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Symbols.check_rounded,
                      fill: 1,
                      size: 9,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class NovelAlignButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const NovelAlignButton({
    super.key,
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(message: label, child: _body(context)),
    );
  }

  Widget _body(BuildContext context) {
    return AnimatedContainer(
      duration: ShioriMotion.standard,
      height: context.shiori.density.minTarget,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: isSelected ? context.shiori.color.chosen : Colors.transparent,
        borderRadius: BorderRadius.circular(ShioriShape.cover),
        border: Border.all(
          color: isSelected
              ? context.shiori.color.accent
              : context.shiori.color.hairline,
          width: isSelected ? 1.5 : 1,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(ShioriShape.cover),
          child: Center(
            child: Icon(
              icon,
              size: 18,
              color: isSelected
                  ? context.shiori.color.accentInk
                  : context.shiori.color.fg,
            ),
          ),
        ),
      ),
    );
  }
}

class NovelModeChipButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const NovelModeChipButton({
    super.key,
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primaryColor = context.shiori.color.accent;
    return Semantics(
      button: true,
      selected: isSelected,
      child: _body(context, primaryColor),
    );
  }

  Widget _body(BuildContext context, Color primaryColor) {
    return AnimatedContainer(
      duration: ShioriMotion.standard,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: isSelected ? context.shiori.color.chosen : Colors.transparent,
        borderRadius: BorderRadius.circular(ShioriShape.card),
        border: Border.all(
          color: isSelected ? primaryColor : context.shiori.color.hairline,
          width: isSelected ? 1.5 : 1,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(ShioriShape.card),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: ShioriSpace.s8,
              vertical: ShioriSpace.s8,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.max,
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: isSelected
                      ? context.shiori.color.accentInk
                      : context.shiori.color.fg,
                ),
                const SizedBox(width: ShioriSpace.s8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: context.shiori.text.meta.fontSize,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: context.shiori.color.fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
