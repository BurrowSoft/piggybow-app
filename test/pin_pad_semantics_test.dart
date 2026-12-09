import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/features/lock/lock_screen.dart';
import 'package:piggybow/features/me/me_app_lock_section.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/theme/theme.dart';

import 'app_lock_test.dart' show FakeBiometrics;
import 'helpers.dart';

/// F-PINPAD-A11Y: the PIN pad as a screen reader sees it. Each key's node is
/// all TalkBack or VoiceOver gets (its InkWell is excluded so the digit isn't
/// read twice), so the node itself must carry the tap. Driven here through
/// semantics actions, never a pointer: a key a pointer can press but a screen
/// reader can't would lock a screen-reader user out of their journal.
void main() {
  late AppLock lock;

  setUp(() {
    lock = AppLock(
      store: MemorySecretStore(),
      biometrics: FakeBiometrics()..has = false,
      firstRun: MemoryFirstRunMarker(),
      iterations: 50,
    );
  });

  Future<void> openLocked(WidgetTester tester, {bool v2 = true}) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    // OK itself is the subject here: a PIN from before F-PIN-AUTOSUBMIT
    // (v2), which the pad checks on OK only. [v2] false: today's PIN, its
    // length known.
    await tester.runAsync(() async {
      await lock.setPin('2468');
      if (v2) await useV2Pin(lock, '2468');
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
  }

  /// The key's node in the live semantics tree, the one a screen reader reads.
  SemanticsFinder node(String id) =>
      find.semantics.byPredicate((n) => n.identifier == id);

  SemanticsData data(String id) => node(id).evaluate().single.getSemanticsData();

  /// Typed the way TalkBack's double-tap does it: the node's tap action.
  Future<void> typeBySemantics(WidgetTester tester, String pin) async {
    for (final digit in pin.split('')) {
      tester.semantics.tap(node('pin-key-$digit'));
      await tester.pump();
    }
    tester.semantics.tap(node('pin-key-ok'));
    await tester.pumpAndSettle();
  }

  testWidgets('every key is a button a screen reader can press, with its name', (
    tester,
  ) async {
    await openLocked(tester);
    final l10n = AppLocalizations.of(tester.element(byId('lock-screen')));
    for (var d = 0; d < 10; d++) {
      expect(node('pin-key-$d'), findsOne, reason: 'pin-key-$d in the tree');
      final k = data('pin-key-$d');
      expect(k.label, '$d');
      expect(k.flagsCollection.isButton, isTrue, reason: '$d');
      expect(k.flagsCollection.isEnabled, Tristate.isTrue, reason: '$d');
      expect(k.hasAction(SemanticsAction.tap), isTrue, reason: '$d: a tap');
    }
    final delete = data('pin-key-delete');
    expect(delete.label, l10n.lockDelete);
    expect(delete.hasAction(SemanticsAction.tap), isTrue, reason: 'delete');
    expect(data('pin-key-ok').hasAction(SemanticsAction.tap), isTrue);
  });

  testWidgets('the right PIN, typed by semantics taps, opens the app', (
    tester,
  ) async {
    await openLocked(tester);
    // Delete works too: a stray digit, then deleted.
    tester.semantics.tap(node('pin-key-7'));
    await tester.pump();
    // A v2 PIN: its length isn't known, so the count alone, never "of 6".
    expect(data('pin-dots').label, '1 digit');
    tester.semantics.tap(node('pin-key-delete'));
    await tester.pump();
    expect(data('pin-dots').label, '0 digits');
    await typeBySemantics(tester, '2468');
    expect(lock.locked, isFalse);
    tester.expectScreen('home-screen');
    expect(byId('lock-screen'), findsNothing);
  });

  testWidgets('during the wait the digits are off, the wait is shown, and '
      'Delete still works', (tester) async {
    await openLocked(tester);
    final l10n = AppLocalizations.of(tester.element(byId('lock-screen')));
    for (var i = 0; i < AppLock.maxTries; i++) {
      await typeBySemantics(tester, '1111');
    }
    expect(lock.waitRemaining, isNotNull, reason: '${AppLock.maxTries} wrong');
    expect(
      find.textContaining(l10n.lockWait(30).split('30').first),
      findsOneWidget,
      reason: 'the wait, in the live region',
    );
    for (var d = 0; d < 10; d++) {
      final k = data('pin-key-$d');
      expect(k.flagsCollection.isEnabled, Tristate.isFalse, reason: '$d: off');
      expect(k.hasAction(SemanticsAction.tap), isFalse, reason: '$d: no tap');
    }
    expect(data('pin-key-ok').flagsCollection.isEnabled, Tristate.isFalse);
    expect(data('pin-key-delete').hasAction(SemanticsAction.tap), isTrue);
    // The ticking countdown stops with the screen.
    await tester.pumpWidget(const SizedBox());
  });

  /// A pad on its own page, as Me → App lock shows it.
  Future<void> pumpPage(WidgetTester tester, Widget body) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: body),
      ),
    );
  }

  /// A PIN check's real async work, then the frames after it.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// Digits by semantics taps, OK not pressed.
  Future<void> digitsBySemantics(WidgetTester tester, String pin) async {
    for (final digit in pin.split('')) {
      tester.semantics.tap(node('pin-key-$digit'));
      await tester.pump();
    }
  }

  testWidgets("Change PIN's current PIN, by semantics taps: the dots say "
      '"n of 4 digits"; during the wait the digits are off and Delete '
      'still works', (tester) async {
    await tester.runAsync(() => lock.setPin('2468'));
    var right = 0;
    await pumpPage(tester, CurrentPinStep(lock: lock, onRight: () => right++));
    expect(node('pin-dots'), findsOne);
    expect(data('pin-dots').label, '0 of 4 digits');
    tester.semantics.tap(node('pin-key-5'));
    await tester.pump();
    expect(data('pin-dots').label, '1 of 4 digits');
    tester.semantics.tap(node('pin-key-delete'));
    await tester.pump();
    expect(data('pin-dots').label, '0 of 4 digits');
    for (var i = 0; i < AppLock.maxTries; i++) {
      await digitsBySemantics(tester, '1111');
      await settle(tester);
    }
    expect(lock.waitRemaining, isNotNull, reason: '${AppLock.maxTries} wrong');
    expect(right, 0);
    for (var d = 0; d < 10; d++) {
      final k = data('pin-key-$d');
      expect(k.flagsCollection.isEnabled, Tristate.isFalse, reason: '$d: off');
      expect(k.hasAction(SemanticsAction.tap), isFalse, reason: '$d: no tap');
    }
    expect(data('pin-key-ok').flagsCollection.isEnabled, Tristate.isFalse);
    expect(data('pin-key-delete').hasAction(SemanticsAction.tap), isTrue);
    // The ticking countdown stops with the page.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new PIN, chosen by semantics taps: the first entry says '
      '"n digits", the confirm step "n of 5 digits"', (tester) async {
    final chosen = <String>[];
    await pumpPage(tester, NewPinPad(onChosen: (p) async => chosen.add(p)));
    expect(node('pin-dots'), findsOne);
    expect(data('pin-dots').label, '0 digits');
    tester.semantics.tap(node('pin-key-1'));
    await tester.pump();
    expect(data('pin-dots').label, '1 digit');
    await digitsBySemantics(tester, '3579');
    expect(data('pin-dots').label, '5 digits');
    tester.semantics.tap(node('pin-key-ok'));
    await settle(tester);
    expect(data('pin-dots').label, '0 of 5 digits');
    await digitsBySemantics(tester, '1357');
    expect(data('pin-dots').label, '4 of 5 digits');
    await digitsBySemantics(tester, '9');
    await settle(tester);
    expect(chosen, ['13579'], reason: 'the 5th digit confirms it');
  });

  test('the dots say the count first, in every language', () async {
    for (final code in ['en', 'de', 'es', 'fr', 'pt']) {
      final l = await AppLocalizations.delegate.load(Locale(code));
      for (var n = 0; n <= 6; n++) {
        for (final said in [l.pinDotsCount(n), l.pinDotsOf(n, 6)]) {
          expect(said, startsWith('$n '), reason: '$code: $said');
        }
      }
    }
  });

  testWidgets('the lock screen with a PIN of known length: the dots say '
      '"n of 4 digits", and its last digit opens the app', (tester) async {
    await openLocked(tester, v2: false);
    expect(node('pin-dots'), findsOne);
    expect(data('pin-dots').label, '0 of 4 digits');
    tester.semantics.tap(node('pin-key-7'));
    await tester.pump();
    expect(data('pin-dots').label, '1 of 4 digits');
    tester.semantics.tap(node('pin-key-delete'));
    await tester.pump();
    expect(data('pin-dots').label, '0 of 4 digits');
    await digitsBySemantics(tester, '246');
    expect(data('pin-dots').label, '3 of 4 digits');
    await digitsBySemantics(tester, '8');
    await settle(tester);
    expect(lock.locked, isFalse, reason: 'the 4th digit checks it');
    tester.expectScreen('home-screen');
  });
}
