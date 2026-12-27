import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/player/providers/state_provider.dart';
import 'package:mangayomi/modules/player/widgets/subtitle_color_editor.dart';
import 'package:mangayomi/modules/player/widgets/subtitle_view.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class SubtitleAppearanceWidget extends ConsumerWidget {
  const SubtitleAppearanceWidget({
    super.key,
    required this.hasSubtitleTrack,
    this.inUse = true,
  });

  final bool hasSubtitleTrack;

  final bool inUse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(subtitleSettingsStateProvider);
    final l10n = context.l10n;
    void change(Map<String, Object> changes, {bool end = true}) => ref
        .read(subtitleSettingsStateProvider.notifier)
        .set(changedSubtitleSettings(settings, changes), end);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: ShioriSpace.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!hasSubtitleTrack)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ShioriSpace.s16,
                0,
                ShioriSpace.s16,
                ShioriSpace.s12,
              ),
              child: Text(
                l10n.no_subtite_warning_message,
                style: context.shiori.caption,
              ),
            ),
          if (inUse) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
              child: SubtitlePreview(settings: settings),
            ),
            const SizedBox(height: ShioriSpace.s8),
            ShioriSliderRow(
              inline: true,
              title: l10n.font_size,
              value: (settings.fontSize ?? 45).toDouble(),
              min: 10,
              max: 120,
              divisions: 110,
              stepTooltips: (l10n.decrease, l10n.increase),
              onChanged: (v) => change({'fontSize': v.round()}, end: false),
              onChangeEnd: (v) => change({'fontSize': v.round()}),
            ),
            ShioriSettingRow(
              title: l10n.text_style,
              choices: ShioriChips(
                children: [
                  FilterChip(
                    label: Text(l10n.bold),
                    selected: settings.useBold ?? true,
                    onSelected: (v) => change({'useBold': v}),
                  ),
                  FilterChip(
                    label: Text(l10n.italic),
                    selected: settings.useItalic ?? false,
                    onSelected: (v) => change({'useItalic': v}),
                  ),
                ],
              ),
            ),
            const SubtitleColorEditor(),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s8),
                child: TextButton(
                  onPressed: () =>
                      ref.read(subtitleSettingsStateProvider.notifier).reset(),
                  child: Text(l10n.reset),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class SubtitlePreview extends StatelessWidget {
  const SubtitlePreview({super.key, required this.settings});

  final PlayerSubtitleSettings settings;

  @override
  Widget build(BuildContext context) => Container(
    height: 56,
    alignment: Alignment.center,
    padding: const EdgeInsets.all(ShioriSpace.s4),
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        // shiori: fake video background
        colors: [Color(0xFF10141F), Color(0xFF4E6F8E), Color(0xFFDCE6EA)],
      ),
      borderRadius: BorderRadius.circular(ShioriShape.card),
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        context.l10n.subtitle_preview_sample,
        style: subtitleStyleOf(settings)
            .copyWith(fontSize: (settings.fontSize ?? 45) * 0.4),
        textScaler: TextScaler.noScaling,
      ),
    ),
  );
}
