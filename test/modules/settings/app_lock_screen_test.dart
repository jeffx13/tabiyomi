import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:mangayomi/core/app_layers.dart';
import 'package:mangayomi/l10n/generated/app_localizations_en.dart';
import 'package:mangayomi/modules/settings/security/app_lock_screen.dart';
import 'package:mangayomi/modules/settings/security/security_screen.dart';
import 'package:mangayomi/providers/security_state_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';

class _Locked extends AppUnlockedState {
  @override
  bool build() => false;
}

class _Prompt {
  var asked = 0;
  Completer<bool>? _answer;

  Future<bool> call(String reason) {
    asked++;
    return (_answer = Completer<bool>()).future;
  }

  void answer(bool authenticated) => _answer!.complete(authenticated);
}

void main() {
  _expectFailure();
  _switchingOn();
  late _Prompt prompt;
  late ProviderContainer container;

  Future<void> pump(
    WidgetTester tester,
    ValueNotifier<bool> obscured, {
    bool lockScreenStaysWhileObscured = true,
  }) async {
    container = ProviderContainer(
      overrides: [appUnlockedStateProvider.overrideWith(_Locked.new)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: testApp(
          Consumer(
            builder: (context, ref, _) => ValueListenableBuilder(
              valueListenable: obscured,
              builder: (_, isObscured, _) {
                final locked = !ref.watch(appUnlockedStateProvider);
                final showLock =
                    locked && (lockScreenStaysWhileObscured || !isObscured);
                return AppLayers(
                  app: const Text('app'),
                  covers: [
                    if (showLock)
                      AppLockScreen(
                        key: const ValueKey(AppLockScreen),
                        authenticate: prompt.call,
                      ),
                    if (isObscured)
                      const ColoredBox(
                        key: ValueKey('cover'),
                        color: Colors.black,
                      ),
                  ],
                );
              },
            ),
          ),
          theme: testTheme(brightness: Brightness.dark),
        ),
      ),
    );
    await tester.pump();
  }

  setUp(() => prompt = _Prompt());

  testWidgets('the secure-screen cover coming up during the prompt neither '
      'drops the unlock nor asks again', (tester) async {
    final obscured = ValueNotifier(false);
    addTearDown(obscured.dispose);
    await pump(tester, obscured);
    expect(prompt.asked, 1);

    obscured.value = true;
    await tester.pump();
    prompt.answer(true);
    await tester.pump();
    obscured.value = false;
    await tester.pumpAndSettle();

    expect(container.read(appUnlockedStateProvider), isTrue);
    expect(find.byType(AppLockScreen), findsNothing);
    expect(prompt.asked, 1);
  });

  testWidgets('a success still unlocks once the lock screen is gone', (
    tester,
  ) async {
    final obscured = ValueNotifier(false);
    addTearDown(obscured.dispose);
    await pump(tester, obscured, lockScreenStaysWhileObscured: false);
    obscured.value = true;
    await tester.pump();
    expect(find.byType(AppLockScreen), findsNothing);

    prompt.answer(true);
    await tester.pump();
    obscured.value = false;
    await tester.pumpAndSettle();

    expect(container.read(appUnlockedStateProvider), isTrue);
    expect(prompt.asked, 1);
  });

  testWidgets('a failed prompt keeps the app locked, the button there to '
      'try again', (tester) async {
    final obscured = ValueNotifier(false);
    addTearDown(obscured.dispose);
    await pump(tester, obscured);
    prompt.answer(false);
    await tester.pumpAndSettle();

    expect(container.read(appUnlockedStateProvider), isFalse);
    expect(find.byType(AppLockScreen), findsOneWidget);
    expect(prompt.asked, 1);
  });
}

void _deviceSaysYes(WidgetTester tester) {
  const channel = MethodChannel('plugins.flutter.io/local_auth');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    channel,
    (call) async => switch (call.method) {
      'getAvailableBiometrics' => ['face'],
      _ => true,
    },
  );
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

void _switchingOn() {
  testWidgets('switching the lock on leaves the app open; leaving or starting '
      'it again locks', (tester) async {
    debugPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugPlatformOverride = null);
    await tester.runAsync(openTestDb);
    _deviceSaysYes(tester);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: testApp(
          Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Column(
                children: [
                  Text('locked: ${ref.watch(appLockedProvider)}'),
                  const Expanded(child: SecurityScreen()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> flip({required bool to}) async {
      await tester.tap(find.text('App lock'));
      await pumpUntil(
        tester,
        () => settingsRepository.current.appLockEnabled == to,
      );
      await tester.pumpAndSettle();
    }

    for (var i = 0; i < 2; i++) {
      await flip(to: true);
      expect(find.text('locked: false'), findsOneWidget);
      container.read(appUnlockedStateProvider.notifier).lock();
      await tester.pump();
      expect(find.text('locked: true'), findsOneWidget);
      container.read(appUnlockedStateProvider.notifier).unlock();
      await tester.pump();

      final started = ProviderContainer();
      addTearDown(started.dispose);
      expect(started.read(appLockedProvider), isTrue);

      await flip(to: false);
      expect(find.text('locked: false'), findsOneWidget);
    }
    await unmountAndClose(tester, isar);
  });
}

void _expectFailure() {
  final en = AppLocalizationsEn();
  String? say(LocalAuthExceptionCode code) =>
      authFailureMessage(LocalAuthException(code: code), en);
  test('backing out is silent, a lockout is explained', () {
    expect(say(LocalAuthExceptionCode.userCanceled), isNull);
    expect(say(LocalAuthExceptionCode.biometricLockout), en.auth_locked_out);
    expect(say(LocalAuthExceptionCode.deviceError), en.auth_failed);
  });
}
