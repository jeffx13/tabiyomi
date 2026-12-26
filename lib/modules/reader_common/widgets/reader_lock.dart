import 'dart:async';

import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/modules/reader_common/widgets/padlock_button.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class ReaderLock {
  final locked = ValueNotifier(false);

  final padlock = ValueNotifier(false);
  Timer? _hide;

  void lock(BuildContext context) {
    locked.value = true;
    if (settingsRepository.current.readerLockExplained == true) return;
    botToast(context.l10n.reader_locked_hint, second: 5);
    settingsRepository.update((s) => s.readerLockExplained = true);
  }

  void unlock() {
    _hide?.cancel();
    padlock.value = false;
    locked.value = false;
  }

  /// Can't notify during teardown, do it right after
  void release() => scheduleMicrotask(unlock);

  void showPadlock() {
    if (!locked.value) return;
    padlock.value = true;
    _hide?.cancel();
    // shiori: time to see and tap it, not an animation
    _hide = Timer(const Duration(seconds: 2), () => padlock.value = false);
  }
}

final readerLock = ReaderLock();

class ReaderPadlock extends StatelessWidget {
  const ReaderPadlock({super.key, required this.onUnlock});

  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    final stays = MediaQuery.accessibleNavigationOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([readerLock.locked, readerLock.padlock]),
      builder: (context, _) => AnimatedSwitcher(
        duration: ShioriMotion.of(context, ShioriMotion.fast),
        child: readerLock.locked.value && (stays || readerLock.padlock.value)
            ? SafeArea(
                minimum: const EdgeInsets.symmetric(
                  horizontal: ShioriSpace.s16,
                  vertical: ShioriSpace.s24,
                ),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: PadlockButton(
                    key: const ValueKey('reader-unlock'),
                    label: context.l10n.unlock,
                    onPressed: () {
                      readerLock.unlock();
                      onUnlock();
                    },
                  ),
                ),
              )
            : const SizedBox.expand(),
      ),
    );
  }
}
