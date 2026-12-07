import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/features/lock/lock_screen.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/theme/theme.dart';

import 'app_lock_test.dart' show FakeBiometrics;
import 'helpers.dart';

/// F-KEY-1: a PIN typed on a keyboard. A digit key (the top row or the
/// number pad) types it, Backspace or Delete takes one off, and Enter is OK
/// (fewer than 4 digits: "Use at least 4 digits."). While one of the pad's
/// keys has the focus, Enter still uses that key.
void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  Future<AppLock> locked(WidgetTester tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final lock = AppLock(
      store: MemorySecretStore(),
      biometrics: FakeBiometrics()..has = false,
      firstRun: MemoryFirstRunMarker(),
      iterations: 50,
    );
    await tester.runAsync(() => lock.setPin('2468'));
    lock.lockNow();
    final app = TestApp(appLock: lock);
    await tester.runAsync(app.openJournal);
    await app.pump(tester);
    for (var i = 0; i < 100 && byId('lock-screen').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    tester.expectScreen('lock-screen');
    return lock;
  }

  /// How many digits the dots show (their label: the count, never the
  /// digits).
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

  Future<void> typeKey(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump();
  }

  Future<void> unlocked(WidgetTester tester, AppLock lock) async {
    for (var i = 0; i < 100 && lock.locked; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  testWidgets('the lock screen: a PIN typed on the top row, then Enter, '
      'unlocks', (tester) async {
    final lock = await locked(tester);
    expect(byId('pin-dots'), findsOneWidget);
    expect(dots(tester), '0');
    for (final k in [
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit8,
    ]) {
      await typeKey(tester, k);
    }
    expect(dots(tester), '4', reason: 'typed digits');
    await typeKey(tester, LogicalKeyboardKey.enter);
    await unlocked(tester, lock);
    expect(lock.locked, isFalse, reason: 'Enter is OK');
    expect(byId('lock-screen'), findsNothing);
  });

  testWidgets('the number pad types; Backspace and Delete take one off; '
      'Enter with fewer than 4 says so', (tester) async {
    final lock = await locked(tester);
    expect(dots(tester), '0');
    await typeKey(tester, LogicalKeyboardKey.numpad1);
    await typeKey(tester, LogicalKeyboardKey.numpad3);
    await typeKey(tester, LogicalKeyboardKey.numpad5);
    expect(dots(tester), '3', reason: 'the number pad');
    await typeKey(tester, LogicalKeyboardKey.backspace);
    expect(dots(tester), '2', reason: 'Backspace');
    await typeKey(tester, LogicalKeyboardKey.delete);
    expect(dots(tester), '1', reason: 'Delete');
    await typeKey(tester, LogicalKeyboardKey.enter);
    expect(find.text(l10n.pinTooShort), findsOneWidget, reason: 'too short');
    expect(dots(tester), '1', reason: 'kept');
    expect(lock.locked, isTrue);
  });

  testWidgets('a key with the focus: Enter uses that key, a typed digit '
      'still types', (tester) async {
    final lock = await locked(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(byId('pin-key-5'), findsOneWidget);
    final five = Focus.of(
      tester.element(
        find.descendant(of: byId('pin-key-5'), matching: find.byType(Center)).first,
      ),
    )..requestFocus();
    await tester.pump();
    expect(five.hasPrimaryFocus, isTrue);
    await typeKey(tester, LogicalKeyboardKey.enter);
    expect(dots(tester), '1', reason: 'Enter on 5 types 5, not OK');
    expect(find.text(l10n.pinTooShort), findsNothing);
    await typeKey(tester, LogicalKeyboardKey.digit7);
    expect(dots(tester), '2', reason: 'a typed digit, the focus on a key');
    expect(lock.locked, isTrue);
  });

  testWidgets('a new PIN, typed twice on a keyboard: chosen', (tester) async {
    String? chosen;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SingleChildScrollView(
              child: NewPinPad(onChosen: (pin) async => chosen = pin),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.lockSetPin), findsOneWidget);
    for (var round = 0; round < 2; round++) {
      for (final k in [
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit5,
        LogicalKeyboardKey.digit7,
      ]) {
        await typeKey(tester, k);
      }
      await typeKey(tester, LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      if (round == 0) {
        expect(find.text(l10n.lockConfirmPin), findsOneWidget, reason: 'then again');
      }
    }
    expect(chosen, '1357');
  });
}
