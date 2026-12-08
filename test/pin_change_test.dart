import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';

import 'app_lock_test.dart' show FakeBiometrics;
import 'helpers.dart';

/// Me → App lock → Change PIN: the current PIN, then the new one twice, then
/// "PIN changed." on Me. Wrong current PINs count toward the lock screen's
/// own wait: Change PIN is no way around it.
void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  /// The clock the lock reads (its waits are wall-clock).
  var now = DateTime.utc(2026, 12, 7, 12);

  Future<AppLock> onMeLock(WidgetTester tester, {bool biometrics = false}) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    now = DateTime.utc(2026, 12, 7, 12);
    final lock = AppLock(
      store: MemorySecretStore(),
      biometrics: FakeBiometrics()..has = biometrics,
      firstRun: MemoryFirstRunMarker(),
      now: () => now,
      iterations: 50,
    );
    await tester.runAsync(() => lock.setPin('2468'));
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

  /// How many digits the dots show (their label: the count).
  String dots(WidgetTester tester) => tester
      .widget<Semantics>(
        find.descendant(
          of: byId('pin-dots'),
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label != null,
          ),
        ),
      )
      .properties
      .label!;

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

  /// [pin] typed on the keyboard, then Enter (F-KEY-1), and the check let
  /// finish.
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

  Future<void> openChange(WidgetTester tester) async {
    await tester.tapId('me-lock-change');
    tester.expectScreen('pin-change-screen');
    expect(find.text(l10n.lockChangeCurrent), findsOneWidget);
  }

  testWidgets('the row: only while the lock is on', (tester) async {
    final lock = await onMeLock(tester);
    expect(byId('me-lock-change'), findsOneWidget);
    expect(
      find.descendant(of: byId('me-lock-change'), matching: find.text(l10n.meLockChangePin)),
      findsOneWidget,
    );
    await tester.runAsync(lock.clear);
    await tester.pumpAndSettle();
    expect(lock.enabled, isFalse);
    expect(byId('me-lock-change'), findsNothing, reason: 'the lock is off');
  });

  testWidgets('the current PIN, the new one twice: "PIN changed.", still '
      'unlocked; the new PIN opens, the old one no longer', (tester) async {
    final lock = await onMeLock(tester);
    await openChange(tester);
    tester.expectScreen('pin-change-screen');
    expect(find.text('Forgot PIN?'), findsNothing, reason: 'no Forgot PIN here');

    await type(tester, '1111');
    expect(find.text(l10n.lockWrongPin), findsOneWidget, reason: 'a wrong one says so');
    expect(find.text(l10n.lockChangeCurrent), findsOneWidget, reason: 'still the current PIN');

    await type(tester, '2468');
    expect(find.text(l10n.lockSetPin), findsOneWidget, reason: 'the new one next');
    await type(tester, '1357');
    expect(find.text(l10n.lockConfirmPin), findsOneWidget);
    await type(tester, '1357');

    tester.expectScreen('me-lock-screen');
    // Reachable, not just there: no lock screen over it, and its rows take
    // a tap (under the lock the app is IgnorePointer).
    expect(byId('lock-screen'), findsNothing, reason: 'not locked');
    expect(byId('me-lock-change').hitTestable(), findsOneWidget);
    expect(byId('pin-change-screen'), findsNothing);
    expect(find.text(l10n.lockPinChanged), findsOneWidget);
    expect(lock.locked, isFalse, reason: 'changing never locks');
    expect(lock.enabled, isTrue);

    lock.lockNow();
    expect(await tester.runAsync(() => lock.unlockWithPin('2468')), isFalse, reason: 'the old PIN');
    expect(await tester.runAsync(() => lock.unlockWithPin('1357')), isTrue, reason: 'the new PIN');
  });

  testWidgets('the new PIN typed differently the second time: start over, '
      'the PIN unchanged', (tester) async {
    final lock = await onMeLock(tester);
    await openChange(tester);
    await type(tester, '2468');
    await type(tester, '1357');
    await type(tester, '1358');
    expect(find.text(l10n.lockPinMismatch), findsOneWidget);
    expect(find.text(l10n.lockSetPin), findsOneWidget);
    // Back: nothing changed.
    await tester.tapId('pin-change-back');
    tester.expectScreen('me-lock-screen');
    expect(find.text(l10n.lockPinChanged), findsNothing);
    lock.lockNow();
    expect(await tester.runAsync(() => lock.unlockWithPin('2468')), isTrue);
  });

  testWidgets('wrong current PINs count toward the lock screen\'s wait: 5 '
      'here, and Change PIN waits; Back and in again, still; the lock '
      'screen waits too, even for the right PIN', (tester) async {
    final lock = await onMeLock(tester);
    await openChange(tester);
    for (var i = 0; i < AppLock.maxTries; i++) {
      await type(tester, '1111');
    }
    expect(lock.waitRemaining, isNotNull, reason: '5 wrong: a wait');
    expect(find.textContaining('Try again in'), findsOneWidget, reason: 'the countdown');
    // The pad does nothing while it waits.
    await type(tester, '2468');
    expect(find.text(l10n.lockSetPin), findsNothing, reason: 'no new PIN while waiting');

    // Back and in again: the wait is still there.
    await tester.tapId('pin-change-back');
    await openChange(tester);
    expect(find.textContaining('Try again in'), findsOneWidget, reason: 'still waiting');

    // The lock screen: the same wait. Not even the right PIN opens.
    lock.lockNow();
    await tester.pumpAndSettle();
    tester.expectScreen('lock-screen');
    expect(find.textContaining('Try again in'), findsWidgets);
    expect(await tester.runAsync(() => lock.unlockWithPin('2468')), isFalse);
    expect(lock.locked, isTrue);

    // Once it's over, the right PIN opens.
    now = now.add(AppLock.firstWait + const Duration(seconds: 1));
    expect(await tester.runAsync(() => lock.unlockWithPin('2468')), isTrue);
  });

  testWidgets('wrong PINs on both add up: 3 here, then 2 on the lock '
      'screen, and it waits', (tester) async {
    final lock = await onMeLock(tester);
    await openChange(tester);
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
    expect(find.textContaining('Try again in'), findsWidgets);
  });

  testWidgets('the other way: wrong PINs on the lock screen are cleared by '
      'the unlock that leads here, so Change PIN starts afresh', (tester) async {
    final lock = await onMeLock(tester);
    lock.lockNow();
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await type(tester, '1111');
    }
    await type(tester, '2468');
    expect(lock.locked, isFalse);
    await openChange(tester);
    // One wrong one here is the first, not the fifth: no wait.
    await type(tester, '1111');
    expect(find.text(l10n.lockWrongPin), findsOneWidget);
    expect(lock.waitRemaining, isNull);
    expect(dots(tester), '0', reason: 'the pad starts over after a wrong one');
  });
}
