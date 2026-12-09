@Tags(['golden'])
library;

import 'package:flutter/material.dart'
    show Brightness, Container, Locale, Localizations, Text, TextAlign;
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/features/me/delete_dialogs.dart' show deletingShowsAfter;
import 'package:piggybow/l10n/gen/app_localizations.dart';

import '../app_lock_test.dart' show FakeBiometrics;
import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

/// Me → App lock with the lock on, and its Change PIN row (CP1); Change
/// PIN's first step, the current PIN (CP2), and a wrong one (CP3). Goldens
/// at 320 dp ×2, light and dark. German and French, the longest of the
/// shipped languages here, are checked on Change PIN at 320 dp ×2 too.
void main() {
  setUpAll(loadAppFonts);

  /// Me → App lock, the lock on with a PIN, in case [c], with [chosen] in
  /// Me → Language.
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
    return lock;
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

  for (final c in layoutCases) {
    testWidgets('CP1 Me → App lock, on: Change PIN under the switch ($c)', (
      tester,
    ) async {
      await open(tester, c);
      await tester.revealId('me-lock-change');
      expect(
        tester.getRect(byId('me-app-lock')).bottom,
        lessThanOrEqualTo(tester.getRect(byId('me-lock-change')).top),
        reason: 'CP1: under the switch',
      );
      await golden(tester, c, 'me', 'lock-on', 'CP1');
    });

    testWidgets('CP2 Change PIN: the current PIN ($c)', (tester) async {
      await open(tester, c);
      await tester.tapId('me-lock-change');
      tester.expectScreen('pin-change-screen');
      await golden(tester, c, 'pin-change', 'current', 'CP2');
    });

    testWidgets('CP3 Change PIN: a wrong current PIN, said gently ($c)', (
      tester,
    ) async {
      await open(tester, c);
      await tester.tapId('me-lock-change');
      for (final digit in '1111'.split('')) {
        await tester.tap(byId('pin-key-$digit'));
        await tester.pump();
      }
      await tester.pinOk('1111'.length);
      await tester.pumpAndSettle();
      expect(find.text('Wrong PIN. Try again.'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('Wrong PIN. Try again.')).textAlign,
        TextAlign.center,
      );
      await golden(tester, c, 'pin-change', 'wrong', 'CP3');
    });

    testWidgets('CP4 Change PIN: the new PIN again, as many dots as the '
        'first entry ($c)', (tester) async {
      await open(tester, c);
      await tester.tapId('me-lock-change');
      // The current PIN, checked at its 4th digit (F-PIN-AUTOSUBMIT).
      for (final digit in '2468'.split('')) {
        await tester.tap(byId('pin-key-$digit'));
        await tester.pump();
      }
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      // A new one of 5 digits, then OK (the first entry is OK only).
      for (final digit in '13579'.split('')) {
        await tester.tap(byId('pin-key-$digit'));
        await tester.pump();
      }
      await tester.pinOk(5);
      await tester.pumpAndSettle();
      // Two of the 5 typed again.
      for (final digit in '13'.split('')) {
        await tester.tap(byId('pin-key-$digit'));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(pinDotsHeld(tester), '2');
      expect(
        find.descendant(
          of: byId('pin-dots').last,
          matching: find.byType(Container),
        ),
        findsNWidgets(5),
        reason: 'as many dots as the first entry',
      );
      await golden(tester, c, 'pin-change', 'confirm', 'CP4');
    });
  }

  // German and French at the narrowest width and the largest text: Change
  // PIN's first step and the wrong-PIN line must fit. (Me → App lock's own
  // fit in these languages is checked with that page's layout.)
  const tight = LayoutCase(320, 2, Brightness.light);
  for (final lang in ['de', 'fr']) {
    final l10n = lookupAppLocalizations(Locale(lang));

    testWidgets('CP2-CP3 in $lang: Change PIN fits ($tight)',
        (tester) async {
      await open(tester, tight, chosen: lang);
      expect(
        Localizations.localeOf(tester.element(byId('me-lock-screen'))),
        Locale(lang),
      );
      await tester.revealId('me-lock-change');
      expect(find.text(l10n.meLockChangePin), findsOneWidget);

      await tester.tapId('me-lock-change');
      tester.expectScreen('pin-change-screen');
      expect(find.text(l10n.lockChangeCurrent), findsOneWidget);
      await expectSoundLayout(tester, reason: 'CP2 $lang');

      for (final digit in '1111'.split('')) {
        await tester.tap(byId('pin-key-$digit'));
        await tester.pump();
      }
      await tester.pinOk('1111'.length);
      await tester.pumpAndSettle();
      expect(find.text(l10n.lockWrongPin), findsOneWidget);
      await expectSoundLayout(tester, reason: 'CP3 $lang');
    });
  }

  // F-PIN-CORRUPT-INAPP: a stored PIN this app can't read: "can't be read",
  // and under the pad the lock screen's "Forgot PIN?" (CP5): English, German
  // and French at 320 dp ×2, light.
  for (final lang in ['en', 'de', 'fr']) {
    final l10n = lookupAppLocalizations(Locale(lang));

    testWidgets('CP5 in $lang: a damaged PIN, "Forgot PIN?" under the pad '
        '($tight)', (tester) async {
      final lock = await open(tester, tight, chosen: lang == 'en' ? null : lang);
      await tester.tapId('me-lock-change');
      tester.expectScreen('pin-change-screen');
      (lock.store as MemorySecretStore).values['app_lock.pin_hash'] =
          'v9:not-a-pin';
      for (final digit in '2468'.split('')) {
        await tester.tap(byId('pin-key-$digit'));
        await tester.pump();
      }
      await tester.pinOk(4);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      expect(find.text(l10n.lockPinUnreadable), findsOneWidget);
      await tester.revealId('pin-forgot');
      expect(
        find.descendant(of: byId('pin-forgot'), matching: find.text(l10n.lockForgot)),
        findsOneWidget,
      );
      expect(
        tester.getRect(byId('pin-dots')).bottom,
        lessThan(tester.getRect(byId('pin-forgot')).top),
        reason: 'under the pad',
      );
      await expectSoundLayout(tester, reason: 'CP5 $lang');
      await expectLayoutGolden(
        tester,
        tight,
        screen: 'pin-change',
        state: lang == 'en' ? 'damaged' : 'damaged-$lang',
        stateId: 'CP5',
      );
    });
  }

  // Erase from Change PIN (a damaged PIN): "Deleting everything…" over the
  // app while the wipe runs. English light and dark, German and French
  // light, at 320 dp ×2.
  for (final (lang, c) in [
    ('en', tight),
    ('en', const LayoutCase(320, 2, Brightness.dark)),
    ('de', tight),
    ('fr', tight),
  ]) {
    final l10n = lookupAppLocalizations(Locale(lang));

    testWidgets('CP6 in $lang: erasing, "Deleting everything…" ($c)', (tester) async {
      final lock = await open(tester, c, chosen: lang == 'en' ? null : lang);
      await tester.tapId('me-lock-change');
      (lock.store as MemorySecretStore).values['app_lock.pin_hash'] =
          'v9:not-a-pin';
      for (final digit in '2468'.split('')) {
        await tester.tap(byId('pin-key-$digit'));
        await tester.pump();
      }
      await tester.pinOk(4);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      await tester.tapId('pin-forgot');
      await tester.tapId('lock-forgot-erase');
      // Tapped, not settled: the wipe waits on the journal's real files.
      await tester.tap(byId('lock-erase-confirm'));
      await tester.pump();
      await tester.pump(deletingShowsAfter + const Duration(milliseconds: 100));
      expect(byId('lock-erase-deleting'), findsOneWidget);
      // The spinner a little way round, not its first frame (a dot).
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(l10n.deleteAllWorking), findsOneWidget);
      final card = tester.getRect(byId('lock-erase-deleting'));
      expect(card.left, greaterThanOrEqualTo(0), reason: 'fits the width');
      expect(card.right, lessThanOrEqualTo(c.width), reason: 'fits the width');
      await expectLayoutGolden(
        tester,
        c,
        screen: 'pin-change',
        state: lang == 'en' ? 'deleting' : 'deleting-$lang',
        stateId: 'CP6',
        settle: false,
      );
      // Then the wipe ends (here a step may fail: no path_provider); either
      // way the spinner is gone.
      for (var i = 0; i < 40 && byId('lock-erase-deleting').evaluate().isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(byId('lock-erase-deleting'), findsNothing);
    });
  }
}
