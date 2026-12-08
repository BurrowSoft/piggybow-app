import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_lock.dart';

import 'app_lock_test.dart' show FakeBiometrics;
import 'helpers.dart';

/// The lock screen by keys alone (a keyboard, a D-pad): Tab reaches the
/// keypad, Enter or Space on a key types its digit, on Delete takes the last
/// one off, and on OK the PIN unlocks Piggybow.
void main() {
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
    // OK itself is the subject here: a PIN from before F-PIN-AUTOSUBMIT
    // (v2), which the pad checks on OK only.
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

  /// The key [id]'s own focus (its InkWell's).
  FocusNode keyFocus(WidgetTester tester, String id) => Focus.of(
    tester.element(find.descendant(of: byId(id), matching: find.byType(Center)).first),
  );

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

  /// [key] pressed on the key [id], once it has the focus.
  Future<void> press(WidgetTester tester, String id, LogicalKeyboardKey key) async {
    final node = keyFocus(tester, id)..requestFocus();
    await tester.pump();
    expect(node.hasPrimaryFocus, isTrue, reason: '$id has the focus');
    await tester.sendKeyEvent(key);
    await tester.pump();
  }

  testWidgets('Tab reaches the keypad: a key gets the focus', (tester) async {
    await locked(tester);
    expect(byId('pin-key-1'), findsOneWidget);
    final one = keyFocus(tester, 'pin-key-1');
    var tabs = 0;
    while (!one.hasPrimaryFocus && tabs < 20) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      tabs++;
    }
    expect(one.hasPrimaryFocus, isTrue, reason: 'pin-key-1 after $tabs Tabs');
    expect(FocusManager.instance.highlightMode, FocusHighlightMode.traditional);
  });

  for (final (name, key) in [
    ('Enter', LogicalKeyboardKey.enter),
    ('Space', LogicalKeyboardKey.space),
  ]) {
    testWidgets('$name on a key types its digit; on Delete takes one off', (
      tester,
    ) async {
      await locked(tester);
      expect(byId('pin-dots'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(dots(tester), '0');
      await press(tester, 'pin-key-2', key);
      expect(dots(tester), '1', reason: '$name on 2');
      await press(tester, 'pin-key-4', key);
      expect(dots(tester), '2', reason: '$name on 4');
      await press(tester, 'pin-key-delete', key);
      expect(dots(tester), '1', reason: '$name on Delete');
    });
  }

  testWidgets('a whole PIN by keys unlocks Piggybow; a wrong one says so', (
    tester,
  ) async {
    final lock = await locked(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();

    // Wrong first: 1111, then OK.
    for (var i = 0; i < 4; i++) {
      await press(tester, 'pin-key-1', LogicalKeyboardKey.enter);
    }
    expect(dots(tester), '4');
    await press(tester, 'pin-key-ok', LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(byId('pin-error'), findsOneWidget, reason: 'a wrong PIN says so');
    tester.expectScreen('lock-screen');
    expect(lock.locked, isTrue);

    // Then 2468: Enter and Space in turn, a slip taken back with Delete.
    await press(tester, 'pin-key-2', LogicalKeyboardKey.enter);
    await press(tester, 'pin-key-4', LogicalKeyboardKey.space);
    await press(tester, 'pin-key-9', LogicalKeyboardKey.enter);
    await press(tester, 'pin-key-delete', LogicalKeyboardKey.space);
    await press(tester, 'pin-key-6', LogicalKeyboardKey.enter);
    await press(tester, 'pin-key-8', LogicalKeyboardKey.space);
    expect(dots(tester), '4');
    await press(tester, 'pin-key-ok', LogicalKeyboardKey.space);
    for (var i = 0; i < 100 && lock.locked; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(lock.locked, isFalse, reason: 'unlocked by keys');
    expect(byId('lock-screen'), findsNothing);
  });
}
