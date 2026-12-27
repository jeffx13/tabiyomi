import 'package:mangayomi/modules/reader_common/widgets/page_color_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/modules/book_reader/book_look.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/book_reader/book_themes.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:shiori/shiori.dart';

String _hex(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

int _argb(String hex) => 0xFF000000 | int.parse(hex.substring(1), radix: 16);

Map<String, String> _themeNames(AppLocalizations l10n) => {
  'auto': l10n.book_theme_auto,
  'white': l10n.book_theme_white,
  'paper': l10n.book_theme_paper,
  'calm': l10n.book_theme_calm,
  'focus': l10n.book_theme_focus,
  'quiet': l10n.book_theme_quiet,
  'night': l10n.book_theme_night,
  'custom': l10n.book_theme_custom,
};

class BookThemePicker extends ConsumerStatefulWidget {
  const BookThemePicker({super.key});

  @override
  ConsumerState<BookThemePicker> createState() => _BookThemePickerState();
}

class _BookThemePickerState extends ConsumerState<BookThemePicker> {
  final _chosen = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chosen.currentContext case final chosen? when chosen.mounted) {
        Scrollable.ensureVisible(chosen, alignment: 0.5);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final o = ref.watchLook(context);
    final names = _themeNames(context.l10n);
    return EdgeFade(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final id in names.keys)
              _ThemeSwatch(
                key: o.theme == id ? _chosen : null,
                label: names[id]!,
                colors: o.colorsOf(id),
                auto: id == 'auto'
                    ? (o.colorsOf(o.lightTheme).bg, o.colorsOf(o.darkTheme).bg)
                    : null,
                selected: o.theme == id,
                onTap: () => ref.setLook(context, (x) => x.theme = id),
              ),
          ],
        ),
      ),
    );
  }
}

class BookThemeRows extends ConsumerWidget {
  const BookThemeRows({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = ref.watchLook(context);
    void set(void Function(BookReaderOptions o) change) =>
        ref.setLook(context, change);
    final l10n = context.l10n;
    final names = _themeNames(l10n);
    Widget pick(String title, String value, ValueChanged<String> onChanged) =>
        ShioriValueRow<String>(
          title: title,
          value: value,
          options: [
            for (final MapEntry(key: id, value: name) in names.entries)
              if (id != 'auto') ShioriChoice(id, name),
          ],
          onChanged: onChanged,
        );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (o.theme == 'auto') ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ShioriSpace.s16,
              ShioriSpace.s16,
              ShioriSpace.s16,
              ShioriSpace.s4,
            ),
            child: ShioriGroupLabel(names['auto']!),
          ),
          pick(
            l10n.book_by_day,
            o.lightTheme,
            (id) => set((x) => x.lightTheme = id),
          ),
          pick(
            l10n.book_at_night,
            o.darkTheme,
            (id) => set((x) => x.darkTheme = id),
          ),
        ],
        if (o.theme == 'custom' ||
            o.theme == 'auto' && {o.lightTheme, o.darkTheme}.contains('custom'))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: PageColorPicker(
                    label: l10n.background,
                    color: _hex(o.customBg),
                    onColorChanged: (c) => set((x) => x.customBg = _argb(c)),
                  ),
                ),
                const SizedBox(width: ShioriSpace.s8),
                Expanded(
                  child: PageColorPicker(
                    label: l10n.text,
                    color: _hex(o.customFg),
                    onColorChanged: (c) => set((x) => x.customFg = _argb(c)),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({
    super.key,
    required this.label,
    required this.colors,
    required this.auto,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final BookTheme colors;

  final (Color, Color)? auto;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.shiori.color;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          borderRadius: BorderRadius.circular(ShioriShape.card),
          onTap: onTap,
          child: Column(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: colors.bg,
                  gradient: switch (auto) {
                    (final light, final dark) => LinearGradient(
                      colors: [light, light, dark, dark],
                      stops: const [0, 0.5, 0.5, 1],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    null => null,
                  },
                  borderRadius: BorderRadius.circular(ShioriShape.card),
                  border: Border.all(
                    color: selected ? c.fg : c.hairline,
                    width: selected ? 3 : 1,
                  ),
                ),
                alignment: Alignment.center,
                child: auto != null
                    ? null
                    : Text(
                        'Aa',
                        style: context.shiori.text.section.copyWith(
                          color: colors.fg,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: selected
                    ? context.shiori.text.meta.copyWith(
                        color: c.fg,
                        fontWeight: FontWeight.w700,
                      )
                    : context.shiori.text.meta,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
