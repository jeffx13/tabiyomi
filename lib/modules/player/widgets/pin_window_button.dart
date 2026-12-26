import 'dart:async';

import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:window_manager/window_manager.dart' show windowManager;

final _pinned = ValueNotifier(false);

bool? _before;

void unpinWindow() {
  final before = _before;
  if (before == null) return;
  _before = null;
  _pinned.value = false;
  unawaited(windowManager.setAlwaysOnTop(before));
}

Future<void> _turnPin() async {
  final now = await windowManager.isAlwaysOnTop();
  _before ??= now;
  await windowManager.setAlwaysOnTop(!now);
  _pinned.value = !now;
}

class PinWindowButton extends StatelessWidget {
  const PinWindowButton({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _pinned,
    builder: (context, pinned, _) => IconButton(
      tooltip: context.l10n.always_on_top,
      isSelected: pinned,
      icon: Icon(
        fill: pinned ? 1 : 0,
        Symbols.push_pin_rounded,
        color: Colors.white,
      ),
      onPressed: _turnPin,
    ),
  );
}
