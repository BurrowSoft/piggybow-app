@Tags(['golden'])
library;

import 'package:flutter/material.dart' show Brightness, Locale, Localizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';

import '../app_lock_test.dart' show FakeBiometrics;
import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

/// Me → App lock, the switch turned off: the page that asks for the current
/// PIN first (LO1), a wrong one (LO2), the wait after five (LO3), and back
/// on App lock with the switch off and "App lock is off." (LO4). Goldens at
/// 320 dp ×2, light and dark; LO1 in German and French at 320 dp ×2 too.
void main() {
  setUpAll(loadAppFonts);

  /// The lock's clock, fixed: the wait's countdown reads the same each run.
  final now = DateTime.utc(2026, 12, 8, 12);

  /// Me → App lock, the lock on with a PIN, in case [c], with [chosen] in
  /// Me → Language; then the switch turned off: the lock-off page.
  Future<AppLock> open(
    WidgetTester tester,
    LayoutCase c, {
    String? chosen,
  }) async {
    setLayout(tester, c);
    final lock = AppLock(
      store: MemorySecretStore(),
      biometrics: FakeBiometrics()..has = false,
      firstRun: MemoryFirstRunMarker(),
      now: () => now,
      iterations: 50,
    );
    await tester.runAsync(() => lock.setPin('2468'));
    final app = TestApp(
      appLock: lock,
      shippedLocales: AppConfig.shippedLanguages,
      chosenLocale: chosen,
    )..prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    await app.pump(tester, location: '/me/lock');
    for (var i = 0; i < 40 && byId('me-lock-screen').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    tester.expectScreen('me-lock-screen');
    await tester.tapId('me-app-lock');
    await tester.pumpAndSettle();
    tester.expectScreen('lock-off-screen');
    return lock;
  }

  /// [pin] on the pad's keys, then OK, and the check let finish.
  Future<void> enter(WidgetTester tester, String pin) async {
    for (final digit in pin.split('')) {
      await tester.tap(byId('pin-key-$digit'));
      await tester.pump();
    }
    await tester.pinOk(pin.length);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Future<void> golden(
    WidgetTester tester,
    LayoutCase c,
    String screen,
    String state,
    String stateId,
  ) async {
    await expectSoundLayout(tester, reason: stateId);
    if (c.takesGolden) {
      await expectLayoutGolden(
        tester,
        c,
        screen: screen,
        state: state,
        stateId: stateId,
      );
    }
  }

  final en = lookupAppLocalizations(const Locale('en'));

  for (final c in layoutCases) {
    testWidgets('LO1 Turn off app lock: the current PIN first ($c)', (
      tester,
    ) async {
      await open(tester, c);
      expect(find.text(en.lockOffTitle), findsOneWidget);
      expect(find.text(en.lockChangeCurrent), findsOneWidget);
      await golden(tester, c, 'lock-off', 'current', 'LO1');
    });

    testWidgets('LO2 Turn off app lock: a wrong PIN ($c)', (tester) async {
      final lock = await open(tester, c);
      await enter(tester, '1111');
      expect(find.text(en.lockWrongPin), findsOneWidget);
      expect(lock.enabled, isTrue);
      await golden(tester, c, 'lock-off', 'wrong', 'LO2');
    });

    testWidgets('LO3 Turn off app lock: the wait after five wrong ($c)', (
      tester,
    ) async {
      final lock = await open(tester, c);
      for (var i = 0; i < AppLock.maxTries; i++) {
        await enter(tester, '1111');
      }
      expect(lock.waitRemaining, isNotNull);
      expect(find.textContaining('Try again in'), findsOneWidget);
      await golden(tester, c, 'lock-off', 'wait', 'LO3');
    });

    testWidgets('LO4 App lock is off: the switch off, the snack ($c)', (
      tester,
    ) async {
      final lock = await open(tester, c);
      await enter(tester, '2468');
      tester.expectScreen('me-lock-screen');
      expect(lock.enabled, isFalse);
      expect(find.text(en.lockOffDone), findsOneWidget);
      await golden(tester, c, 'me', 'lock-off-done', 'LO4');
    });
  }

  // German and French at the narrowest width and the largest text: the
  // title and the pad's line whole.
  const tight = LayoutCase(320, 2, Brightness.light);
  for (final lang in ['de', 'fr']) {
    final l10n = lookupAppLocalizations(Locale(lang));

    testWidgets('LO1 in $lang: Turn off app lock fits ($tight)', (
      tester,
    ) async {
      await open(tester, tight, chosen: lang);
      expect(
        Localizations.localeOf(tester.element(byId('lock-off-screen'))),
        Locale(lang),
      );
      expect(find.text(l10n.lockOffTitle), findsOneWidget, reason: 'the title');
      expect(find.text(l10n.lockChangeCurrent), findsOneWidget);
      await expectSoundLayout(tester, reason: 'LO1 $lang');
      await expectLayoutGolden(
        tester,
        tight,
        screen: 'lock-off',
        state: 'current-$lang',
        stateId: 'LO1',
      );
    });
  }

  // F-PIN-CORRUPT-INAPP: a stored PIN this app can't read: "can't be read",
  // and under the pad the lock screen's "Forgot PIN?" (LO5), English at
  // 320 dp ×2, light.
  testWidgets('LO5 a damaged PIN: "Forgot PIN?" under the pad ($tight)', (
    tester,
  ) async {
    final lock = await open(tester, tight);
    (lock.store as MemorySecretStore).values['app_lock.pin_hash'] =
        'v9:not-a-pin';
    await enter(tester, '2468');
    expect(find.text(en.lockPinUnreadable), findsOneWidget);
    await tester.revealId('pin-forgot');
    expect(
      find.descendant(of: byId('pin-forgot'), matching: find.text(en.lockForgot)),
      findsOneWidget,
    );
    expect(
      tester.getRect(byId('pin-dots')).bottom,
      lessThan(tester.getRect(byId('pin-forgot')).top),
      reason: 'under the pad',
    );
    await expectSoundLayout(tester, reason: 'LO5');
    await expectLayoutGolden(
      tester,
      tight,
      screen: 'lock-off',
      state: 'damaged',
      stateId: 'LO5',
    );
  });
}
