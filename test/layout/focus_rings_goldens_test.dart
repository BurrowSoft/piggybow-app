// Goldens: the keyboard focus ring, at 320 dp ×2, light and dark, as a
// keyboard leaves the app. The theme's (FR1–FR4): the back button on
// Categories (an icon button), the add sheet's "Worth it" chip,
// Timeline's + button, and Undo after a Delete by key (FR4, F-UNDO-1).
// The rows' (FocusRing, FR5–FR7): a Timeline row, Me's Home currency row
// and its letters switch.
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/semantics_id.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

void main() {
  setUpAll(loadAppFonts);

  Future<void> open(WidgetTester tester, LayoutCase c, String location) async {
    setLayout(tester, c);
    final app = TestApp(currency: 'USD')..prefs.appearance = c.appearance;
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
    await app.pump(tester, location: location);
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
  }
}
