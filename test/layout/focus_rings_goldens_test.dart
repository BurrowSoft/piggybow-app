// Goldens: the keyboard focus ring, at 320 dp ×2, light and dark, as a
// keyboard leaves the app. The theme's (FR1–FR4): the back button on
// Categories (an icon button), the add sheet's "Worth it" chip,
// Timeline's + button, and Undo after a Delete by key (FR4, F-UNDO-1).
// The rows' (FocusRing, FR5–FR7): a Timeline row, Me's Home currency row
// and its letters switch. The other families' (F3, FR8–FR14): a category
// tile, a goal card, a key of the lock's keypad, the pill's selected
// segment and the one beside it (decision 153: the selected one's ring
// outside it, also in Apricot, dark: FR11a), a tab, and a segmented
// button's selected segment and the other one (FR14b).
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/core/semantics_id.dart';
import 'package:piggybow/features/plus/fake_plus_store.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';
import 'package:piggybow/features/plus/plus_store.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/theme/palettes.dart';

import '../app_lock_test.dart' show FakeBiometrics;
import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

void main() {
  setUpAll(loadAppFonts);

  /// The app at [location] with one spend; [goal] adds a goal, [lock] locks
  /// it with a PIN, [palette] turns Plus on with that palette chosen.
  Future<void> open(
    WidgetTester tester,
    LayoutCase c,
    String location, {
    bool goal = false,
    bool lock = false,
    PlusPalette? palette,
  }) async {
    setLayout(tester, c);
    final appLock = lock
        ? AppLock(
            store: MemorySecretStore(),
            biometrics: FakeBiometrics()..has = false,
            firstRun: MemoryFirstRunMarker(),
            iterations: 50,
          )
        : null;
    if (appLock != null) {
      await tester.runAsync(() => appLock.setPin('2468'));
      appLock.lockNow();
    }
    final app = palette == null
        ? TestApp(currency: 'USD', appLock: appLock)
        : TestApp(
            currency: 'USD',
            config: const AppConfig(flavor: Flavor.staging, plusEnabled: true),
            plus: PlusEntitlement(
              store: FakePlusStore()
                ..owns = const [
                  PlusProof(token: 't1', productId: plusPlayProductId),
                ],
              hint: MemoryPlusHint(),
              clock: testClock,
            ),
          );
    app
      ..prefs.appearance = c.appearance
      ..prefs.palette = palette?.name;
    await tester.runAsync(app.openJournal);
    await tester.runAsync(
      () => app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 1250,
        currency: 'USD',
        localDate: '2026-10-01',
        category: SpendCategory.food,
        feeling: Feeling.worthIt,
        note: 'Lunch with Mai',
      ),
    );
    if (goal) {
      final t = DateTime.utc(2026, 9);
      await tester.runAsync(
        () => app.journal.putGoal(
          Goal(
            id: 'g1',
            name: 'Bike',
            targetMinor: 100000,
            createdAt: t,
            updatedAt: t,
            status: GoalStatus.active,
          ),
        ),
      );
    }
    await app.pump(tester, location: location);
    final ready = lock ? byId('lock-screen') : find.byType(Scaffold);
    for (var i = 0; i < 100 && ready.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// Tab until what has the focus is inside [isTarget]'s widget.
  Future<void> tabUntil(WidgetTester tester, bool Function(BuildContext focus) isTarget) async {
    for (var i = 0; i < 60; i++) {
      final focus = FocusManager.instance.primaryFocus?.context;
      if (focus != null && isTarget(focus)) return;
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    fail('Tab never reached it');
  }

  bool inTestId(BuildContext focus, String id) {
    var found = false;
    focus.visitAncestorElements((e) {
      final w = e.widget;
      if (w is TestId && w.id == id) found = true;
      return !found;
    });
    return found;
  }

  for (final c in layoutCases.where((c) => c.takesGolden)) {
    testWidgets('FR1 Categories, its back button focused with a keyboard ($c)', (tester) async {
      await open(tester, c, '/me');
      await tester.revealId('me-categories');
      await tester.tapId('me-categories');
      tester.expectScreen('categories-screen');
      await tabUntil(tester, (f) => f.findAncestorWidgetOfExactType<BackButton>() != null);
      await expectLayoutGolden(
        tester,
        c,
        screen: 'categories',
        state: 'back-keyboard',
        stateId: 'FR1',
        keyboardFocus: true,
      );
    });

    testWidgets('FR2 the add sheet, "Worth it" focused with a keyboard ($c)', (tester) async {
      await open(tester, c, '/timeline');
      await tester.tapId('tl-add');
      await tabUntil(tester, (f) => inTestId(f, 'add-feel-worth'));
      await expectLayoutGolden(
        tester,
        c,
        screen: 'add-sheet',
        state: 'chip-keyboard',
        stateId: 'FR2',
        keyboardFocus: true,
      );
    });

    testWidgets('FR3 Timeline, its + button focused with a keyboard ($c)', (tester) async {
      await open(tester, c, '/timeline');
      await tabUntil(tester, (f) => inTestId(f, 'tl-add'));
      await expectLayoutGolden(
        tester,
        c,
        screen: 'timeline',
        state: 'add-keyboard',
        stateId: 'FR3',
        keyboardFocus: true,
      );
    });

    testWidgets('FR4 "Deleted." after a Delete by key: Undo has the focus '
        '(F-UNDO-1) ($c)', (tester) async {
      await open(tester, c, '/timeline');
      await tester.tapId('tl-row-entry-1');
      await tester.pressId('edit-delete');
      expect(find.text('Deleted.'), findsOneWidget);
      expect(
        tester.focusIn(
          find.ancestor(of: find.text('Undo'), matching: find.byType(TextButton)),
        ),
        isTrue,
      );
      await expectLayoutGolden(
        tester,
        c,
        screen: 'timeline',
        state: 'deleted-undo-keyboard',
        stateId: 'FR4',
        keyboardFocus: true,
      );
    });

    // Rows (FocusRing): a Timeline row, a Me row and a Me switch.
    testWidgets('FR5 Timeline, a row focused with a keyboard ($c)', (tester) async {
      await open(tester, c, '/timeline');
      await tabUntil(tester, (f) => inTestId(f, 'tl-row-entry-1'));
      await expectLayoutGolden(
        tester,
        c,
        screen: 'timeline',
        state: 'row-keyboard',
        stateId: 'FR5',
        keyboardFocus: true,
      );
    });

    testWidgets('FR6 Me, the Home currency row focused with a keyboard ($c)', (tester) async {
      await open(tester, c, '/me');
      await tabUntil(tester, (f) => inTestId(f, 'me-currency'));
      await expectLayoutGolden(
        tester,
        c,
        screen: 'me',
        state: 'row-keyboard',
        stateId: 'FR6',
        keyboardFocus: true,
      );
    });

    testWidgets("FR7 Me, the pig's letters switch focused with a keyboard ($c)", (tester) async {
      await open(tester, c, '/me');
      await tabUntil(tester, (f) => inTestId(f, 'me-letters'));
      await expectLayoutGolden(
        tester,
        c,
        screen: 'me',
        state: 'switch-keyboard',
        stateId: 'FR7',
        keyboardFocus: true,
      );
    });

    // The other families (F3).
    testWidgets('FR8 the add sheet, a category tile focused with a keyboard '
        '($c)', (tester) async {
      await open(tester, c, '/timeline');
      await tester.tapId('tl-add');
      await tabUntil(tester, (f) => inTestId(f, 'add-cat-food'));
      await expectLayoutGolden(
        tester,
        c,
        screen: 'add-sheet',
        state: 'tile-keyboard',
        stateId: 'FR8',
        keyboardFocus: true,
      );
    });

    testWidgets('FR9 Home, the goal card focused with a keyboard ($c)', (
      tester,
    ) async {
      await open(tester, c, '/', goal: true);
      await tabUntil(tester, (f) => inTestId(f, 'goal-card'));
      await expectLayoutGolden(
        tester,
        c,
        screen: 'home',
        state: 'goal-card-keyboard',
        stateId: 'FR9',
        keyboardFocus: true,
      );
    });

    testWidgets("FR10 the lock's keypad, a key focused with a keyboard ($c)", (
      tester,
    ) async {
      await open(tester, c, '/', lock: true);
      tester.expectScreen('lock-screen');
      await tabUntil(tester, (f) => inTestId(f, 'pin-key-5'));
      await expectLayoutGolden(
        tester,
        c,
        screen: 'lock',
        state: 'key-keyboard',
        stateId: 'FR10',
        keyboardFocus: true,
      );
    });

    testWidgets("FR11 Summary's pill, the selected segment focused with a "
        'keyboard: its ring outside it ($c)', (tester) async {
      await open(tester, c, '/summary');
      await tabUntil(tester, (f) => inTestId(f, 'sum-week'));
      await expectLayoutGolden(
        tester,
        c,
        screen: 'summary',
        state: 'pill-selected-keyboard',
        stateId: 'FR11',
        keyboardFocus: true,
      );
    });

    testWidgets("FR12 Summary's pill, the segment beside the selected one "
        'focused with a keyboard: its ring inside it ($c)', (tester) async {
      await open(tester, c, '/summary');
      await tabUntil(tester, (f) => inTestId(f, 'sum-month'));
      await expectLayoutGolden(
        tester,
        c,
        screen: 'summary',
        state: 'pill-segment-keyboard',
        stateId: 'FR12',
        keyboardFocus: true,
      );
    });

    testWidgets('FR13 the tabs, Timeline focused with a keyboard ($c)', (
      tester,
    ) async {
      await open(tester, c, '/');
      await tabUntil(tester, (f) => inTestId(f, 'tab-timeline'));
      await expectLayoutGolden(
        tester,
        c,
        screen: 'home',
        state: 'tab-keyboard',
        stateId: 'FR13',
        keyboardFocus: true,
      );
    });

    // The segmented buttons: the ring wraps the whole button, and the
    // focused segment has its own fill (option b), whether it's the selected
    // one (FR14) or the other (FR14b).
    for (final (stateId, id, state, what) in const [
      ('FR14', 'add-seg-spent', 'segmented-keyboard', 'Spent, selected,'),
      (
        'FR14b',
        'add-seg-saved',
        'segmented-unselected-keyboard',
        'Saved, with Spent selected,',
      ),
    ]) {
      testWidgets('$stateId the add sheet, $what focused with a keyboard '
          '($c)', (tester) async {
        await open(tester, c, '/timeline');
        await tester.tapId('tl-add');
        // A key first (focus shown as for a keyboard), then the focus on the
        // segment's own button: its id is on its label, inside that button.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        final label = find.descendant(
          of: find.byWidgetPredicate((w) => w is TestId && w.id == id),
          matching: find.byType(Text),
        );
        expect(label, findsOneWidget);
        Focus.of(tester.element(label)).requestFocus();
        await tester.pumpAndSettle();
        expect(
          FocusManager.instance.highlightMode,
          FocusHighlightMode.traditional,
        );
        await expectLayoutGolden(
          tester,
          c,
          screen: 'add-sheet',
          state: state,
          stateId: stateId,
          keyboardFocus: true,
        );
      });
    }
  }

  // Decision 153's hardest pair: the selected segment's accent in Apricot,
  // dark (the ring on it would be 1.66:1), so its ring runs outside it.
  final dark = layoutCases.firstWhere(
    (c) => c.takesGolden && c.brightness == Brightness.dark,
  );
  testWidgets("FR11a Summary's pill in Apricot, the selected segment focused "
      'with a keyboard ($dark)', (tester) async {
    await open(tester, dark, '/summary', palette: PlusPalette.apricot);
    await tabUntil(tester, (f) => inTestId(f, 'sum-week'));
    await expectLayoutGolden(
      tester,
      dark,
      screen: 'summary',
      state: 'pill-selected-keyboard-apricot',
      stateId: 'FR11a',
      keyboardFocus: true,
    );
  });
}
