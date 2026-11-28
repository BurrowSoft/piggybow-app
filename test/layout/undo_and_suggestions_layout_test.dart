// Goldens at 320 dp ×2, light and dark: "Deleted." with Undo (UD1), with
// its repeat line (UD2).
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/repeat/repeat.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';
import 'stress.dart';

/// In every layout case: Timeline right after a delete, "Deleted." with
/// Undo, and for an entry of a repeat that still runs, the line under it
/// saying the repeat goes on.
void main() {
  setUpAll(loadAppFonts);

  /// Timeline over three entries: a spend with the longest note (entry-1),
  /// a repeat's first entry, rent every month on the 1st (entry-3, its
  /// repeat entry-2), and a save (entry-4).
  Future<TestApp> open(WidgetTester tester, LayoutCase c) async {
    setLayout(tester, c);
    final app = TestApp(currency: 'USD')..prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() async {
      await app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: amountMax,
        currency: 'USD',
        localDate: '2026-09-30',
        category: SpendCategory.fun,
        feeling: Feeling.notSure,
        note: note80,
      );
      await app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 120000,
        currency: 'USD',
        localDate: '2026-10-01',
        category: SpendCategory.home,
        note: 'Rent',
        repeat: const RepeatSchedule.monthly(1),
        today: '2026-10-01',
      );
      await app.journal.addEntry(
        type: EntryType.saved,
        amountMinor: 2500,
        currency: 'USD',
        localDate: '2026-10-02',
        note: 'Coins',
      );
    });
    await app.pump(tester);
    await tester.tapId('tab-timeline');
    await tester.pumpAndSettle();
    return app;
  }

  /// Opens [row]'s edit sheet, once it has read its entry, and deletes it.
  Future<void> delete(WidgetTester tester, String row) async {
    await tester.revealId(row);
    await tester.pumpAndSettle();
    // Near its top: a tall row's middle can sit under the tab bar.
    await tester.tapAt(tester.getRect(byId(row)).topLeft + const Offset(24, 16));
    await tester.pumpAndSettle();
    await tester.tap(byId('edit-delete'));
    await tester.pumpAndSettle();
  }

  for (final c in layoutCases) {
    testWidgets('UD1 Deleted, with Undo ($c)', (tester) async {
      final app = await open(tester, c);
      await delete(tester, 'tl-row-entry-1');
      expect(find.text('Deleted.'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
      expect(await tester.runAsync(() => app.journal.entry('entry-1')), isNull);
      await expectSoundLayout(tester, reason: 'UD1');
      if (c.takesGolden) {
        await expectLayoutGolden(
          tester,
          c,
          screen: 'timeline',
          state: 'deleted-undo',
          stateId: 'UD1',
        );
      }
    });

    testWidgets("UD2 Deleted, with Undo: the repeat's line ($c)", (
      tester,
    ) async {
      final app = await open(tester, c);
      await delete(tester, 'tl-row-entry-3');
      expect(
        find.text('It will still repeat. To stop it: Me → Repeating entries.'),
        findsOneWidget,
      );
      expect(await tester.runAsync(() => app.journal.entry('entry-3')), isNull);
      await expectSoundLayout(tester, reason: 'UD2');
      if (c.takesGolden) {
        await expectLayoutGolden(
          tester,
          c,
          screen: 'timeline',
          state: 'deleted-repeat',
          stateId: 'UD2',
        );
      }
    });
  }
}
