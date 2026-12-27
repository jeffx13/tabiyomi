// shiori-file: page colors the reader picks
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

Color parsePageColor(String hex, {Color? fallback}) {
  final digits = hex.trim().replaceAll('#', '');
  final value = int.tryParse(digits, radix: 16);
  return switch ((value, digits.length)) {
    (final rgb?, 6) => Color(0xFF000000 | rgb),
    (final argb?, 8) => Color(argb),
    _ => fallback ?? Colors.grey,
  };
}

final _choices = <(Color, String Function(AppLocalizations l10n))>[
  (Colors.white, (l10n) => l10n.page_color_white),
  (Colors.black, (l10n) => l10n.page_color_black),
  (const Color(0xFF292832), (l10n) => l10n.page_color_night),
  (const Color(0xFFF5E6D3), (l10n) => l10n.page_color_sepia),
  (const Color(0xFF5F4B32), (l10n) => l10n.page_color_coffee),
  (const Color(0xFFCCCCCC), (l10n) => l10n.page_color_silver),
  (Colors.grey[800]!, (l10n) => l10n.page_color_graphite),
  (Colors.grey[300]!, (l10n) => l10n.page_color_mist),
  (Colors.brown[100]!, (l10n) => l10n.page_color_paper),
  (Colors.blue[100]!, (l10n) => l10n.page_color_sky),
  (Colors.green[100]!, (l10n) => l10n.page_color_mint),
  (Colors.amber[100]!, (l10n) => l10n.page_color_honey),
];

class PageColorPicker extends StatelessWidget {
  const PageColorPicker({
    super.key,
    required this.label,
    required this.color,
    required this.onColorChanged,
  });

  final String label;
  final String color;
  final ValueChanged<String> onColorChanged;

  void _pick(BuildContext context) => showDialog<void>(
    context: context,
    builder: (context) => ShioriDialog(
      title: context.l10n.select_label_color(label),
      content: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (choice, name) in _choices)
            _swatch(context, choice, name(context.l10n)),
        ],
      ),
      actions: [
        ShioriButton.quiet(
          label: context.l10n.cancel,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );

  Widget _swatch(BuildContext context, Color choice, String name) {
    final chosen = choice.toARGB32() == parsePageColor(color).toARGB32();
    final tokens = context.shiori;
    return Tooltip(
      message: name,
      child: Semantics(
        button: true,
        selected: chosen,
        label: name,
        child: AnimatedContainer(
          duration: ShioriMotion.standard,
          width: 48,
          height: 48,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: choice,
            borderRadius: BorderRadius.circular(ShioriShape.cover),
            border: Border.all(
              color: chosen ? tokens.color.accentInk : tokens.color.fgMuted,
              width: chosen ? 2.5 : 1,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () {
                final hex = choice.toARGB32().toRadixString(16).substring(2);
                onColorChanged('#${hex.toUpperCase()}');
                Navigator.of(context).pop();
              },
              borderRadius: BorderRadius.circular(ShioriShape.cover),
              child: chosen
                  ? Center(
                      child: Icon(
                        Symbols.check_circle_rounded,
                        fill: 1,
                        size: 22,
                        color: ShioriColors.onFill(choice),
                      ),
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final small = TextStyle(fontSize: tokens.text.badge.fontSize);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        border: Border.all(color: tokens.color.hairline),
        borderRadius: BorderRadius.circular(ShioriShape.card),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => _pick(context),
          borderRadius: BorderRadius.circular(ShioriShape.card),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: ShioriSpace.s12,
              vertical: ShioriSpace.s8,
            ),
            child: Row(
              spacing: ShioriSpace.s8,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: parsePageColor(color),
                    borderRadius: BorderRadius.circular(ShioriShape.cover),
                    border: Border.all(
                      color: tokens.color.hairline,
                      width: 1.5,
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: small.copyWith(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        color,
                        style: small.copyWith(
                          color: tokens.color.fgMuted,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Symbols.palette_rounded,
                  color: tokens.color.accent.withValues(
                    alpha: Alphas.accentTint,
                  ),
                  size: 16,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
