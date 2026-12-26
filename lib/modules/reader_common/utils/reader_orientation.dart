import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/screen_brightness.dart';
import 'package:mangayomi/utils/rotation_lock.dart';
import 'package:shiori/shiori.dart';

bool get readerOrientationSupported => isMobile && !isTv;

void applyReaderOrientation(int value) {
  if (!readerOrientationSupported) return;
  RotationLock.setOrientations(switch (value) {
    1 => const [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown],
    2 => const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ],
    _ => const [],
  });
}

void releaseReaderOrientation() => applyReaderOrientation(0);

List<ShioriChoice<int>> _orientations(BuildContext context) => [
  ShioriChoice(0, context.l10n.orientation_free),
  ShioriChoice(1, context.l10n.orientation_portrait),
  ShioriChoice(2, context.l10n.orientation_landscape),
];

Future<void> pickReaderOrientation(BuildContext context, WidgetRef ref) async {
  final orientation = ref.read(readerOrientationStateProvider.notifier);
  final picked = await showShioriChoice<int>(
    context,
    title: context.l10n.reader_orientation,
    selected: ref.read(readerOrientationStateProvider),
    options: _orientations(context),
  );
  if (picked != null) orientation.set(picked);
}

Future<void> showReaderBrightness(BuildContext context) =>
    showShioriSheet<void>(
      context,
      builder: (_) => const Padding(
        padding: EdgeInsets.symmetric(vertical: ShioriSpace.s8),
        child: ReaderScreenBrightnessRow(),
      ),
    );

class ReaderOrientationRow extends ConsumerWidget {
  const ReaderOrientationRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!readerOrientationSupported) return const SizedBox.shrink();
    return ShioriValueRow<int>(
      title: context.l10n.reader_orientation,
      value: ref.watch(readerOrientationStateProvider),
      options: _orientations(context),
      onChanged: (v) =>
          ref.read(readerOrientationStateProvider.notifier).set(v),
    );
  }
}

void applyReaderScreenBrightness(int value) {
  if (value < 0) {
    ScreenBrightness.reset();
  } else {
    ScreenBrightness.set(value / 100);
  }
}

class ReaderScreenBrightnessRow extends ConsumerStatefulWidget {
  const ReaderScreenBrightnessRow({super.key});

  @override
  ConsumerState<ReaderScreenBrightnessRow> createState() =>
      _ReaderScreenBrightnessRowState();
}

class _ReaderScreenBrightnessRowState
    extends ConsumerState<ReaderScreenBrightnessRow> {
  double _system = 50;

  @override
  void initState() {
    super.initState();
    if (ref.read(readerScreenBrightnessStateProvider) < 0) {
      unawaited(_askSystem());
    }
  }

  Future<void> _askSystem() async {
    final now = await ScreenBrightness.current();
    if (now != null && mounted) {
      setState(() => _system = (now * 100).clamp(1, 100));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ScreenBrightness.isSupported) return const SizedBox.shrink();
    final l10n = context.l10n;
    final value = ref.watch(readerScreenBrightnessStateProvider);
    final system = value < 0;
    final shown = system ? _system : value.toDouble();
    final notifier = ref.read(readerScreenBrightnessStateProvider.notifier);
    return ShioriSliderRow(
      title: l10n.screen_brightness,
      subtitle: system ? l10n.screen_brightness_system : null,
      value: shown,
      min: 1,
      max: 100,
      divisions: 99,
      valueLabel: (v) => system ? '' : '${v.round()}%',
      defaultValue: system ? shown : -1,
      onReset: () async {
        notifier.set(-1);
        await ScreenBrightness.reset();
        await _askSystem();
      },
      resetTooltip: l10n.reset,
      onChanged: (v) => notifier.set(v.round(), end: false),
      onChangeEnd: (v) => notifier.set(v.round()),
    );
  }
}
