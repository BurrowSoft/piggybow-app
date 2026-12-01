// Goldens at 320 dp ×2, light and dark: "Deleted." with Undo (UD1), with
// its repeat line (UD2), and the suggestions under the note (NS1).
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/features/add/entry_sheet.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/repeat/repeat.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';
import 'stress.dart';

/// In every layout case: Timeline right after a delete, "Deleted." with
/// Undo, and for an entry of a repeat that still runs, the line under it
/// saying the repeat goes on; and the Add sheet's note with earlier notes
/// suggested under it, the longest note there is among them.
void main() {
  setUpAll(loadAppFonts);

  Finder sheetList() => find
      .descendant(of: find.byType(EntrySheet), matching: find.byType(Scrollable))
      .first;

  /// Scrolls the sheet until [id] is on screen, then lets the frame settle.
  Future<void> reveal(WidgetTester tester, String id) async {
    await tester.scrollUntilVisible(byId(id), 120, scrollable: sheetList());
    await tester.pumpAndSettle();
  }

  /// The checks on every part of the sheet, scrolled through top to bottom.
  Future<void> checkSheet(WidgetTester tester, String state) async {
    final position = tester.state<ScrollableState>(sheetList()).position;
    position.jumpTo(0);
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await expectSoundLayout(
        tester,
        reason: '$state at ${position.pixels.round()}',
      );
      if (position.pixels >= position.maxScrollExtent) break;
      position.jumpTo(
        (position.pixels + position.viewportDimension * 0.7).clamp(
          0.0,
          position.maxScrollExtent,
        ),
      );
      await tester.pump();
    }
  }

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
        find.text('It will still repeat. To stop it: Me\u00a0→ Repeating entries.'),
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

    testWidgets('NS1 the note, with earlier notes suggested under it ($c)', (
      tester,
    ) async {
      setLayout(tester, c);
      final clock = MovableClock(DateTime.utc(2026, 10, 1, 1));
      final app = TestApp(currency: 'USD', clock: clock)
        ..prefs.appearance = c.appearance;
      await tester.runAsync(app.openJournal);
      await tester.runAsync(() async {
        // Oldest first: the longest note there is, in Food; one in Fun; the
        // newest in Food.
        for (final (i, (note, category)) in [
          (note80, SpendCategory.food),
          ('Lucky draw at the fair', SpendCategory.fun),
          ('Lunch at the market', SpendCategory.food),
        ].indexed) {
          clock.now = DateTime.utc(2026, 10, 1, 1, i);
          await app.journal.addEntry(
            type: EntryType.spent,
            amountMinor: 1250,
            currency: 'USD',
            localDate: '2026-10-01',
            category: category,
            note: note,
          );
        }
      });
      await app.pump(tester);
      await tester.tapId('home-add');
      await reveal(tester, 'add-cat-food');
      await tester.tap(byId('add-cat-food'));
      await tester.pump();
      await reveal(tester, 'add-note');
      await tester.enterId('add-note', 'Lu');
      // Food's first, the newest first; then Fun's.
      for (final (i, note) in [
        'Lunch at the market',
        note80,
        'Lucky draw at the fair',
      ].indexed) {
        expect(
          find.descendant(
            of: byId('add-note-suggestion-$i'),
            matching: find.text(note),
          ),
          findsOneWidget,
          reason: 'NS1 chip $i',
        );
      }
      await checkSheet(tester, 'NS1');
      if (c.takesGolden) {
        // The keyboard down, and the note at the sheet's top, its
        // suggestions under it.
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        // checkSheet ended at the bottom; the note is above, so from the top.
        tester.state<ScrollableState>(sheetList()).position.jumpTo(0);
        await tester.pump();
        await reveal(tester, 'add-note');
        await tester.pumpAndSettle();
        await expectLayoutGolden(
          tester,
          c,
          screen: 'add-sheet',
          state: 'note-suggestions',
          stateId: 'NS1',
        );
      }
    });
  }
}
