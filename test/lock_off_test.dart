import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';

import 'app_lock_test.dart' show FakeBiometrics;
import 'helpers.dart';

/// A store whose PIN can't be read just then (an iPhone locked again
/// mid-check), as in app_lock_unreadable_test.
class _LockedPhoneStore extends MemorySecretStore {
  bool locked = false;
  bool writesFail = false;

  @override
  Future<String?> read(String key) async {
    if (locked && values.containsKey(key)) throw SecretUnavailable(key);
    return super.read(key);
  }

  @override
  Future<void> write(String key, String value) async {
    if (writesFail) throw const FileSystemException('not written');
    await super.write(key, value);
  }
}

/// Me → App lock → the switch off: the current PIN first (or the
/// fingerprint or face when they're on), then "App lock is off.". Back or a
/// failed check changes nothing; wrong PINs share the lock screen's wait.
void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  /// The clock the lock reads (its waits are wall-clock).
  var now = DateTime.utc(2026, 12, 7, 12);

  Future<AppLock> onMeLock(
    WidgetTester tester, {
    FakeBiometrics? bio,
    bool biometricsOn = false,
    MemorySecretStore? store,
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    now = DateTime.utc(2026, 12, 7, 12);
    final lock = AppLock(
      store: store ?? MemorySecretStore(),
      biometrics: bio ?? (FakeBiometrics()..has = false),
      firstRun: MemoryFirstRunMarker(),
      now: () => now,
      iterations: 50,
    );
    await tester.runAsync(() => lock.setPin('2468'));
    if (biometricsOn) {
      await tester.runAsync(() => lock.setBiometrics(on: true));
    }
    final app = TestApp(appLock: lock);
    await tester.runAsync(app.openJournal);
    await app.pump(tester, location: '/me');
    for (var i = 0; i < 40 && byId('me-happy').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.tapId('me-lock');
    tester.expectScreen('me-lock-screen');
    return lock;
  }

  const digits = [
    LogicalKeyboardKey.digit0,
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
  ];

  /// [pin] typed on the keyboard, then Enter, and the check let finish.
  Future<void> type(WidgetTester tester, String pin) async {
    for (final c in pin.split('')) {
      await tester.sendKeyEvent(digits[int.parse(c)]);
      await tester.pump();
    }
    // A pad that knows the length has checked it at the last digit.
    await tester.pinEnter(pin.length);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// The switch turned off: the lock-off page.
  Future<void> switchOff(WidgetTester tester) async {
    await tester.tapId('me-app-lock');
    await tester.pumpAndSettle();
  }

  /// The App lock switch's value; the App lock page may be under the
  /// lock-off page (offstage), so it's found there too.
  bool switchValue(WidgetTester tester) => tester
      .widget<SwitchListTile>(
        find.descendant(
          of: find.bySemanticsIdentifier('me-app-lock', skipOffstage: false),
          matching: find.byType(SwitchListTile, skipOffstage: false),
        ),
      )
      .value;

  void expectStillOn(WidgetTester tester, AppLock lock) {
    expect(lock.enabled, isTrue, reason: 'the lock is still on');
    expect(switchValue(tester), isTrue, reason: 'the switch still shows on');
    expect(find.text(l10n.lockOffDone), findsNothing);
  }

  void expectOff(WidgetTester tester, AppLock lock) {
    tester.expectScreen('me-lock-screen');
    expect(byId('lock-off-screen'), findsNothing);
    expect(lock.enabled, isFalse, reason: 'the lock is off');
    expect(find.text(l10n.lockOffDone), findsOneWidget, reason: 'the snack');
    expect(switchValue(tester), isFalse, reason: 'the switch shows off');
  }

  testWidgets('1. the switch off asks for the current PIN; the lock stays '
      'on meanwhile', (tester) async {
    final lock = await onMeLock(tester);
    await switchOff(tester);
    tester.expectScreen('lock-off-screen');
    expect(find.text(l10n.lockOffTitle), findsOneWidget, reason: 'the title');
    expect(find.text(l10n.lockChangeCurrent), findsOneWidget, reason: 'the current PIN');
    expect(find.text('Forgot PIN?'), findsNothing, reason: 'no Forgot PIN here');
    expect(byId('lock-off-biometrics'), findsNothing, reason: 'biometrics off');
    expectStillOn(tester, lock);
  });

  testWidgets('2. a wrong PIN says so; the lock stays on', (tester) async {
    final lock = await onMeLock(tester);
    await switchOff(tester);
    await type(tester, '1111');
    expect(find.text(l10n.lockWrongPin), findsOneWidget);
    tester.expectScreen('lock-off-screen');
    expectStillOn(tester, lock);
  });

  testWidgets('3. the right PIN: off, "App lock is off.", the switch off; '
      'never locked on the way', (tester) async {
    final store = MemorySecretStore();
    final lock = await onMeLock(tester, store: store);
    expect(store.values.keys, contains('app_lock.pin_hash'), reason: 'presence first');
    await switchOff(tester);
    await type(tester, '2468');
    expectOff(tester, lock);
    expect(
      store.values.keys.where((k) => k.startsWith('app_lock.')),
      isEmpty,
      reason: 'nothing of the lock left in the store',
    );
    expect(lock.locked, isFalse);
    tester.expectScreen('me-lock-screen');
    expect(byId('me-app-lock'), findsOneWidget, reason: 'presence first: the switch');
    expect(byId('me-lock-change'), findsNothing, reason: 'Change PIN only while on');
  });

  testWidgets('4. Back changes nothing', (tester) async {
    final lock = await onMeLock(tester);
    await switchOff(tester);
    await type(tester, '1111');
    await tester.tapId('lock-off-back');
    tester.expectScreen('me-lock-screen');
    expectStillOn(tester, lock);
    lock.lockNow();
    expect(await tester.runAsync(() => lock.unlockWithPin('2468')), isTrue, reason: 'same PIN');
  });

  testWidgets('5. wrong PINs share the lock screen\'s wait: 5 here and it '
      'waits; Back and in again, still; the lock screen waits too',
      (tester) async {
    final lock = await onMeLock(tester);
    await switchOff(tester);
    for (var i = 0; i < AppLock.maxTries; i++) {
      await type(tester, '1111');
    }
    expect(lock.waitRemaining, isNotNull, reason: '5 wrong: a wait');
    expect(find.textContaining('Try again in'), findsOneWidget, reason: 'the countdown');
    await type(tester, '2468');
    expectStillOn(tester, lock);

    await tester.tapId('lock-off-back');
    await switchOff(tester);
    expect(find.textContaining('Try again in'), findsOneWidget, reason: 'still waiting');

    lock.lockNow();
    await tester.pumpAndSettle();
    tester.expectScreen('lock-screen');
    expect(await tester.runAsync(() => lock.unlockWithPin('2468')), isFalse);

    now = now.add(AppLock.firstWait + const Duration(seconds: 1));
    expect(await tester.runAsync(() => lock.unlockWithPin('2468')), isTrue);
  });

  testWidgets('5b. 3 wrong here, then 2 on the lock screen: a wait', (tester) async {
    final lock = await onMeLock(tester);
    await switchOff(tester);
    for (var i = 0; i < 3; i++) {
      await type(tester, '1111');
    }
    expect(lock.waitRemaining, isNull, reason: '3: no wait yet');
    lock.lockNow();
    await tester.pumpAndSettle();
    tester.expectScreen('lock-screen');
    await type(tester, '1111');
    expect(lock.waitRemaining, isNull, reason: '4: no wait yet');
    await type(tester, '1111');
    expect(lock.waitRemaining, isNotNull, reason: '3 + 2 = 5: a wait');
  });

  testWidgets('6a. biometrics on and passed as the page shows: off', (tester) async {
    final bio = FakeBiometrics();
    final lock = await onMeLock(tester, bio: bio, biometricsOn: true);
    await switchOff(tester);
    expect(bio.asked, 1, reason: 'asked once as the page shows');
    expectOff(tester, lock);
  });

  testWidgets('6b. biometrics on and failed: still on, the button asks '
      'again, and the PIN still works', (tester) async {
    final bio = FakeBiometrics()..pass = false;
    final lock = await onMeLock(tester, bio: bio, biometricsOn: true);
    await switchOff(tester);
    expect(bio.asked, 1);
    tester.expectScreen('lock-off-screen');
    expectStillOn(tester, lock);
    expect(byId('lock-off-biometrics'), findsOneWidget, reason: 'the button');

    await tester.tapId('lock-off-biometrics');
    await tester.pumpAndSettle();
    expect(bio.asked, 2, reason: 'the button asks again');
    expectStillOn(tester, lock);

    await type(tester, '2468');
    expectOff(tester, lock);
  });

  testWidgets('6c. biometrics on the phone but off in the app: no prompt, '
      'no button', (tester) async {
    final bio = FakeBiometrics();
    final lock = await onMeLock(tester, bio: bio);
    await switchOff(tester);
    tester.expectScreen('lock-off-screen');
    expect(byId('pin-dots'), findsOneWidget, reason: 'presence first: the pad');
    expect(bio.asked, 0);
    expect(byId('lock-off-biometrics'), findsNothing);
    expectStillOn(tester, lock);
  });

  testWidgets('7. couldn\'t check just now: said so, and never a wrong try',
      (tester) async {
    final store = _LockedPhoneStore();
    final lock = await onMeLock(tester, store: store);
    await switchOff(tester);
    store.locked = true;
    for (var i = 0; i < AppLock.maxTries; i++) {
      await type(tester, '1111');
    }
    expect(find.text(l10n.lockReadRetry), findsOneWidget);
    expect(lock.waitRemaining, isNull, reason: 'not counted');
    expectStillOn(tester, lock);
    store.locked = false;
    await type(tester, '2468');
    expectOff(tester, lock);
  });

  testWidgets('8. stricter changes ask nothing: biometrics off, "Lock '
      'after" back to Immediately', (tester) async {
    final bio = FakeBiometrics();
    final lock = await onMeLock(tester, bio: bio, biometricsOn: true);
    await tester.runAsync(() => lock.setLockAfter(LockAfter.fiveMinutes));
    await tester.pumpAndSettle();

    await tester.tapId('me-lock-biometrics');
    await tester.pumpAndSettle();
    tester.expectScreen('me-lock-screen');
    expect(byId('lock-off-screen'), findsNothing);
    expect(lock.biometricsOn, isFalse);

    await tester.tapId('me-lock-after-immediately');
    await tester.pumpAndSettle();
    tester.expectScreen('me-lock-screen');
    expect(byId('lock-off-screen'), findsNothing);
    expect(lock.lockAfter, LockAfter.immediately);
    expect(bio.asked, 0);
    expect(lock.enabled, isTrue);
  });

  testWidgets('9. Back says where it goes: "Back to App lock"', (tester) async {
    await onMeLock(tester);
    await switchOff(tester);
    expect(
      find.descendant(of: byId('lock-off-back'), matching: find.byTooltip(l10n.navBackTo(l10n.meLock))),
      findsOneWidget,
    );
  });
}
