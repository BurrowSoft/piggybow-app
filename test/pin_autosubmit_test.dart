import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/features/lock/lock_screen.dart';
import 'package:piggybow/features/me/me_app_lock_section.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/theme/theme.dart';

import 'app_lock_test.dart' show FakeBiometrics;
import 'helpers.dart';
import 'pin_v3_test.dart' show HeldReadStore;

/// F-PIN-AUTOSUBMIT on the pads: a PIN whose length is known (v3) is
/// checked as its last digit is typed, with that many dots; one check is
/// one try, and nothing typed during it counts; a PIN from before (v2)
/// keeps 6 dots and OK until its first right entry. The first new-PIN
/// entry stays OK only. F-WAIT-ROUND: the wait reads whole seconds,
/// rounded up only when there's a fraction.
void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  late MemorySecretStore secrets;
  late FakeBiometrics bio;
  late AppLock lock;
  var now = DateTime.utc(2026, 12, 8, 9);

  void makeLock([MemorySecretStore? store]) {
    secrets = store ?? MemorySecretStore();
    lock = AppLock(
      store: secrets,
      biometrics: bio,
      firstRun: MemoryFirstRunMarker(),
      now: () => now,
      iterations: 50,
    );
  }

  setUp(() {
    now = DateTime.utc(2026, 12, 8, 9);
    bio = FakeBiometrics()..has = false;
    makeLock();
  });

  /// The app, locked. [stored] in place of a PIN set the usual way (v3).
  Future<TestApp> openLocked(
    WidgetTester tester, {
    String pin = '2468',
    String? stored,
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      if (stored == null) {
        await lock.setPin(pin);
      } else {
        await lock.setPin('9999');
        await secrets.write('app_lock.pin_hash', stored);
        await lock.load();
      }
    });
    lock.lockNow();
    final app = TestApp(appLock: lock);
    await tester.runAsync(app.openJournal);
    await app.pump(tester);
    for (var i = 0; i < 100 && byId('lock-screen').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    tester.expectScreen('lock-screen');
    return app;
  }

  String held(WidgetTester tester) => pinDotsHeld(tester);

  int dots(WidgetTester tester) => find
      .descendant(of: byId('pin-dots'), matching: find.byType(Container))
      .evaluate()
      .length;

  Future<void> digits(WidgetTester tester, String pin) async {
    for (final d in pin.split('')) {
      await tester.tap(byId('pin-key-$d'));
      await tester.pump();
    }
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// The wrong tries counted (the stored count).
  int fails() {
    final f = secrets.values['app_lock.fails'];
    if (f == null) return 0;
    return (jsonDecode(f) as Map<String, dynamic>)['count'] as int? ?? 0;
  }

  group('the lock screen, a v3 PIN', () {
    testWidgets('4 dots; the 4th digit opens it, no OK', (tester) async {
      await openLocked(tester);
      expect(byId('pin-dots'), findsOneWidget);
      expect(dots(tester), 4);
      await digits(tester, '2468');
      await settle(tester);
      expect(byId('lock-screen'), findsNothing);
      expect(lock.locked, isFalse);
    });

    testWidgets('6 digits: 6 dots, checked at the 6th', (tester) async {
      await openLocked(tester, pin: '864213');
      expect(byId('pin-dots'), findsOneWidget);
      expect(dots(tester), 6);
      await digits(tester, '86421');
      expect(held(tester), '5', reason: 'one short: nothing yet');
      expect(lock.locked, isTrue);
      await digits(tester, '3');
      await settle(tester);
      expect(lock.locked, isFalse);
    });

    testWidgets('one digit short does nothing: no check, no try',
        (tester) async {
      await openLocked(tester);
      expect(byId('pin-dots'), findsOneWidget);
      await digits(tester, '246');
      await settle(tester);
      expect(held(tester), '3');
      expect(byId('pin-error'), findsNothing);
      expect(lock.locked, isTrue);
      expect(fails(), 0);
    });

    testWidgets('a wrong PIN at its last digit: "Wrong PIN", one try, the '
        'pad empty', (tester) async {
      await openLocked(tester);
      expect(byId('pin-dots'), findsOneWidget);
      await digits(tester, '1111');
      await settle(tester);
      expect(find.text(l10n.lockWrongPin), findsOneWidget);
      expect(fails(), 1);
      expect(held(tester), '0');
      tester.expectScreen('lock-screen');
    });

    testWidgets('5 wrong at the last digit: the wait, as with OK; it reads '
        '30 seconds, not 31', (tester) async {
      await openLocked(tester);
      expect(byId('pin-dots'), findsOneWidget);
      for (var i = 0; i < AppLock.maxTries; i++) {
        await digits(tester, '1111');
        await settle(tester);
      }
      expect(fails(), AppLock.maxTries);
      expect(lock.waitRemaining, AppLock.firstWait);
      expect(find.text(l10n.lockWait(30)), findsOneWidget);
      expect(find.text(l10n.lockWait(31)), findsNothing);
      // The digits are off during the wait: nothing is checked.
      await tester.tap(byId('pin-key-2'));
      await tester.pump();
      expect(held(tester), '0');
    });

    testWidgets('a screen reader types it: the last digit checks it too',
        (tester) async {
      await openLocked(tester);
      expect(byId('pin-dots'), findsOneWidget);
      for (final d in '2468'.split('')) {
        tester.semantics.tap(
          find.semantics.byPredicate((n) => n.identifier == 'pin-key-$d'),
        );
        await tester.pump();
      }
      await settle(tester);
      expect(lock.locked, isFalse);
    });
  });

  group('during the check: digits, OK and Enter do nothing (AS-4)', () {
    late HeldReadStore slow;
    setUp(() {
      slow = HeldReadStore();
      makeLock(slow);
    });

    testWidgets('a wrong PIN, slow to check: what\'s typed meanwhile is '
        'dropped, one try only', (tester) async {
      await openLocked(tester);
      expect(byId('pin-dots'), findsOneWidget);
      slow.holdNextHashRead();
      await digits(tester, '1111');
      expect(held(tester), '0', reason: 'the check started');
      // Meanwhile: two more digits, OK, and Enter.
      await digits(tester, '55');
      await tester.tap(byId('pin-key-ok'));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(held(tester), '0', reason: 'no stray dots');
      expect(find.text(l10n.pinTooShort), findsNothing, reason: 'OK ignored');
      slow.release();
      await settle(tester);
      expect(find.text(l10n.lockWrongPin), findsOneWidget);
      expect(fails(), 1, reason: 'one check, one try');
      expect(held(tester), '0');
      // The pad takes digits again.
      await digits(tester, '2');
      expect(held(tester), '1');
    });

    testWidgets('the right PIN, OK tapped during the check: opens once, no '
        'second check', (tester) async {
      await openLocked(tester);
      expect(byId('pin-dots'), findsOneWidget);
      slow.holdNextHashRead();
      await digits(tester, '2468');
      await tester.tap(byId('pin-key-ok'));
      await tester.pump();
      expect(find.text(l10n.pinTooShort), findsNothing);
      slow.release();
      await settle(tester);
      expect(lock.locked, isFalse);
      expect(fails(), 0);
    });
  });

  group('a v2 PIN (from before): 6 dots and OK, until its first right '
      'entry; then v3', () {
    testWidgets('upgrade: opens on OK, becomes v3, and the next unlock '
        'checks at the 4th digit with 4 dots', (tester) async {
      await openLocked(tester, stored: v2PinValue('2468'));
      expect(byId('pin-dots'), findsOneWidget);
      expect(dots(tester), 6);
      await digits(tester, '2468');
      await settle(tester);
      expect(held(tester), '4', reason: 'not checked without OK');
      expect(lock.locked, isTrue);
      await tester.tap(byId('pin-key-ok'));
      await settle(tester);
      expect(lock.locked, isFalse);
      // The rewrite ran in the pumps above (a memory store).
      await tester.pump();
      expect(secrets.values['app_lock.pin_hash'], startsWith('v3:4:'));

      lock.lockNow();
      await tester.pumpAndSettle();
      tester.expectScreen('lock-screen');
      expect(dots(tester), 4);
      await digits(tester, '2468');
      await settle(tester);
      expect(lock.locked, isFalse, reason: 'no OK this time');
    });
  });

  testWidgets('a stored PIN the app can\'t read: "can\'t be read", and '
      'Forgot PIN still leads to a new PIN (v3)', (tester) async {
    await openLocked(tester, stored: 'v2:not:a-pin');
    expect(byId('pin-dots'), findsOneWidget);
    expect(dots(tester), 6);
    await digits(tester, '2468');
    await tester.tap(byId('pin-key-ok'));
    await settle(tester);
    expect(find.text(l10n.lockPinUnreadable), findsOneWidget, reason: 'damaged: said so');
    expect(find.text(l10n.lockReadRetry), findsNothing, reason: 'not "in a moment"');
    expect(lock.locked, isTrue);
    expect(fails(), 0, reason: 'never a try');
    expect(byId('lock-forgot'), findsOneWidget);
    await tester.tapId('lock-forgot');
    await tester.tapId('lock-forgot-device');
    expect(find.text(l10n.lockSetPin), findsOneWidget);
    await digits(tester, '1357');
    await tester.pinOk(4);
    await tester.pumpAndSettle();
    await digits(tester, '1357');
    await settle(tester);
    expect(lock.locked, isFalse);
    expect(secrets.values['app_lock.pin_hash'], startsWith('v3:4:'));
  });

  group('a new PIN (AS-6)', () {
    Future<List<String>> pad(WidgetTester tester) async {
      final chosen = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: NewPinPad(onChosen: (p) async => chosen.add(p)),
          ),
        ),
      );
      return chosen;
    }

    testWidgets('the first entry: 6 dots, OK only, any length 4–6',
        (tester) async {
      await pad(tester);
      expect(byId('pin-dots'), findsOneWidget);
      expect(dots(tester), 6);
      await digits(tester, '13579');
      await tester.pump();
      expect(held(tester), '5', reason: 'not taken without OK');
      expect(find.text(l10n.lockSetPin), findsOneWidget);
      await tester.tap(byId('pin-key-ok'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.lockConfirmPin), findsOneWidget);
    });

    testWidgets('the confirm step: as many dots as the first, checked at '
        'the last; a mismatch starts over', (tester) async {
      final chosen = await pad(tester);
      expect(byId('pin-dots'), findsOneWidget);
      await digits(tester, '13579');
      await tester.tap(byId('pin-key-ok'));
      await tester.pumpAndSettle();
      expect(dots(tester), 5);
      await digits(tester, '13578');
      await tester.pumpAndSettle();
      expect(find.text(l10n.lockPinMismatch), findsOneWidget);
      expect(find.text(l10n.lockSetPin), findsOneWidget);
      expect(chosen, isEmpty);
      await digits(tester, '13579');
      await tester.tap(byId('pin-key-ok'));
      await tester.pumpAndSettle();
      await digits(tester, '13579');
      await tester.pumpAndSettle();
      expect(chosen, ['13579'], reason: 'no OK on the confirm step');
    });
  });

  testWidgets('Change PIN and lock-off\'s current PIN (CurrentPinStep): '
      'checked at the last digit', (tester) async {
    await tester.runAsync(() => lock.setPin('24680'));
    var right = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CurrentPinStep(lock: lock, onRight: () => right++),
        ),
      ),
    );
    expect(byId('pin-dots'), findsOneWidget);
    expect(dots(tester), 5);
    await digits(tester, '11111');
    await settle(tester);
    expect(find.text(l10n.lockWrongPin), findsOneWidget);
    expect(fails(), 1);
    await digits(tester, '24680');
    await settle(tester);
    expect(right, 1);
  });

  test('F-WAIT-ROUND: whole seconds, up only for a fraction', () {
    expect(waitSeconds(const Duration(seconds: 30)), 30);
    expect(waitSeconds(const Duration(milliseconds: 29400)), 30);
    expect(waitSeconds(const Duration(seconds: 29)), 29);
    expect(waitSeconds(const Duration(microseconds: 29000001)), 30);
    expect(waitSeconds(const Duration(milliseconds: 200)), 1);
    expect(waitSeconds(const Duration(seconds: 1)), 1);
  });
}
