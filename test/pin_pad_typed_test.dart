import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SemanticsData, SemanticsNode;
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
    // Enter itself is the subject here: a PIN from before F-PIN-AUTOSUBMIT
    // (v2), which the pad checks on Enter or OK only.
    await tester.runAsync(() async {
      await lock.setPin('2468');
      await useV2Pin(lock, '2468');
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

  testWidgets('by touch and for a screen reader, nothing changes: the pad '
      'holds the focus but nothing is drawn, and it is no stop of its own', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await locked(tester);
    expect(FocusManager.instance.highlightMode, FocusHighlightMode.touch);
    // The pad took the focus as it showed (typed digits go to it)…
    final pad = find.byWidgetPredicate(
      (w) => w is Focus && w.focusNode?.debugLabel == 'pin-pad',
    );
    expect(pad, findsOneWidget);
    expect(
      Focus.of(tester.element(find.descendant(of: pad, matching: find.byType(Column)).first))
          .hasPrimaryFocus,
      isTrue,
      reason: 'the pad has the focus',
    );
    // …but by touch no ring shows anywhere on the lock screen.
    final rings = find.descendant(
      of: byId('lock-screen'),
      matching: find.byWidgetPredicate(
        (w) => w is DecoratedBox && w.decoration is ShapeDecoration,
      ),
    );
    expect(byId('lock-screen'), findsOneWidget);
    expect(rings, findsNothing, reason: 'no outline by touch');

    // A screen reader's stops: every focusable node is a button (its keys,
    // Forgot PIN); the pad adds none of its own.
    final screen = tester.getSemantics(byId('lock-screen'));
    final focusable = <SemanticsData>[];
    void look(SemanticsNode node) {
      final data = node.getSemanticsData();
      if (data.flagsCollection.isFocused != Tristate.none) focusable.add(data);
      node.visitChildren((child) {
        look(child);
        return true;
      });
    }

    look(screen);
    expect(focusable, isNotEmpty, reason: 'Forgot PIN at least');
    for (final data in focusable) {
      expect(
        data.flagsCollection.isButton,
        isTrue,
        reason: 'a focusable node that is no button: "${data.label}"',
      );
    }
    // The first stop says something.
    final first = tester.semantics.simulatedAccessibilityTraversal().first;
    expect(first.getSemanticsData().label, isNotEmpty);
    semantics.dispose();
  });

  testWidgets('locked while a note had the focus (typed into by keys): the '
      'pad takes the focus, typed digits go to it, the note keeps its text', (
    tester,
  ) async {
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
    final app = TestApp(appLock: lock);
    await tester.runAsync(app.openJournal);
    await app.pump(tester);
    await tester.pumpAndSettle();
    expect(lock.locked, isFalse);
    await tester.tapId('home-add');
    await tester.pumpAndSettle();
    await tester.revealId('add-note');
    await tester.enterId('add-note', 'Lunch');
    // By keys from here on (a Tab), then back to the note.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    tester.focusOfId('add-note').requestFocus();
    await tester.pumpAndSettle();
    expect(tester.focusOfId('add-note').hasPrimaryFocus, isTrue, reason: 'the note has it');

    lock.lockNow();
    for (var i = 0; i < 100 && byId('lock-screen').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    tester.expectScreen('lock-screen');
    expect(tester.focusOfId('add-note').hasPrimaryFocus, isFalse, reason: 'the pad took it');
    for (final k in [
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit8,
    ]) {
      await typeKey(tester, k);
    }
    // The digits went to the pad: its 4th checks the PIN (F-PIN-AUTOSUBMIT).
    await tester.pinEnter(4);
    await unlocked(tester, lock);
    expect(lock.locked, isFalse);
    expect(byId('lock-screen'), findsNothing);
    expect(byId('add-note'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.descendant(of: byId('add-note'), matching: find.byType(TextField))).controller?.text,
      'Lunch',
      reason: 'the note kept its text',
    );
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
