import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/core/semantics_id.dart';
import 'package:piggybow/features/add/entry_sheet.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/money/rate.dart';
import 'package:piggybow/repeat/repeat.dart';
import 'package:piggybow/router.dart';

import 'helpers.dart';

/// Undo after delete (feature 26), on screen: Delete in the edit sheet asks
/// nothing; the screen it was opened from says "Deleted." for 5 seconds with
/// Undo, which puts the entry back exactly as it was. Without Undo it stays
/// gone. With TalkBack or VoiceOver on, Undo waits until it's used.
void main() {
  // Tests run on Friday 2 October 2026, 08:30 in Bangkok (helpers.dart).
  final t = DateTime.utc(2026, 9, 20);

  Future<TestApp> open(
    WidgetTester tester, {
    required Future<void> Function(TestApp app) seed,
    String? location,
    MovableClock? clock,
    AppConfig? config,
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final app = config == null
        ? TestApp(clock: clock)
        : TestApp(clock: clock, config: config);
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() => seed(app));
    await app.pump(tester, location: location);
    if (location == null) await tester.tapId('tab-timeline');
    await tester.pumpAndSettle();
    return app;
  }

  Future<List<Entry>> entries(WidgetTester tester, TestApp app) async =>
      (await tester.runAsync(app.journal.entries))!;

  Future<void> coffee(TestApp app) => app.journal.addEntry(
    type: EntryType.spent,
    amountMinor: 8900,
    currency: 'THB',
    localDate: '2026-10-01',
    category: SpendCategory.food,
    feeling: Feeling.worthIt,
    note: 'Coffee',
  );

  Future<void> delete(WidgetTester tester, String rowId) async {
    await tester.tapId(rowId);
    await tester.tapId('edit-delete');
  }

  testWidgets('Delete asks nothing; Undo puts the entry back, every field as '
      'it was', (tester) async {
    final eur = parseRate('39.12', RateDirection.toHome, mark: '.').rate!;
    // 08:00 in Bangkok: added, then edited ten minutes later.
    final clock = MovableClock(DateTime.utc(2026, 10, 2, 1));
    late Entry before;
    final app = await open(
      tester,
      clock: clock,
      seed: (app) async {
        final added = await app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: 1234,
          currency: 'EUR',
          localDate: '2026-09-28',
          category: SpendCategory.food,
          feeling: Feeling.notSure,
          note: 'Crepes',
          rate: eur,
        );
        clock.now = DateTime.utc(2026, 10, 2, 1, 10);
        before = await app.journal.updateEntry(
          added.copyWith(note: 'Crepes by the river'),
        );
        clock.now = DateTime.utc(2026, 10, 2, 1, 30);
      },
    );
    await delete(tester, 'tl-row-${before.id}');
    expect(find.text('Deleted.'), findsOneWidget);
    expect(byId('delete-confirm'), findsNothing, reason: 'nothing is asked');
    expect(byId('edit-save'), findsNothing, reason: 'the sheet closed');
    expect(await entries(tester, app), isEmpty);
    expect(find.text('Deleted.'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    final back = await tester.runAsync(() => app.journal.entry(before.id));
    expect(back, before, reason: 'the same id, day, times, rate and all');
    expect(byId('tl-row-${before.id}'), findsOneWidget, reason: 'Timeline hears it');
    expect(find.text('Deleted.'), findsNothing);
  });

  testWidgets('without Undo, "Deleted." goes after 8 seconds, and the entry '
      'stays gone', (tester) async {
    final app = await open(tester, seed: coffee);
    await delete(tester, 'tl-row-entry-1');
    expect(find.text('Deleted.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget, reason: 'still offered at 7 s');
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();
    expect(find.text('Deleted.'), findsNothing);
    expect(find.text('Undo'), findsNothing);
    expect(await entries(tester, app), isEmpty);
    expect(byId('tl-empty-add'), findsOneWidget);
    // Its window closed: the record kept for Undo is gone from memory too.
    final gone = await tester.runAsync(() async {
      try {
        await app.journal.restoreEntry('entry-1');
        return false;
      } on StateError {
        return true;
      }
    });
    expect(gone, isTrue, reason: 'nothing left to put back');
  });

  test('a deleted entry is kept only until it is forgotten', () async {
    final store = await JournalStore.inMemory(
      clock: Clock(fixed: DateTime.utc(2026, 10, 2, 1, 30)),
    );
    addTearDown(store.close);
    final e = await store.addEntry(
      type: EntryType.spent,
      amountMinor: 8900,
      currency: 'THB',
      localDate: '2026-10-01',
      category: SpendCategory.food,
      note: 'Coffee',
    );
    await store.deleteEntry(e.id);
    await store.forgetDeleted(e.id);
    await expectLater(store.restoreEntry(e.id), throwsStateError);
    await store.forgetDeleted('never-there');
  });

  testWidgets('with TalkBack or VoiceOver on, Undo stays until it is used', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final app = await open(tester, seed: coffee);
    await delete(tester, 'tl-row-entry-1');
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget, reason: 'no time limit');
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect((await entries(tester, app)).single.note, 'Coffee');
  });

  testWidgets("with the repeat's line, Undo is still a real button: named, "
      'focusable, 48 dp, and it stays while a screen reader is on', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final semantics = tester.ensureSemantics();
    // Rent every month on the 1st since September: October's is the
    // repeat's own entry, and the repeat still runs.
    final app = await open(
      tester,
      seed: (app) => app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 1200000,
        currency: 'THB',
        localDate: '2026-09-01',
        category: SpendCategory.home,
        note: 'Rent',
        repeat: const RepeatSchedule.monthly(1),
        today: '2026-09-01',
      ),
    );
    const id = 'repeat-entry-1-2026-10-01';
    for (var i = 0; i < 60 && byId('tl-row-$id').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.revealId('tl-row-$id');
    await delete(tester, 'tl-row-$id');
    await tester.pumpAndSettle();
    expect(
      find.text('It will still repeat. To stop it: Me\u00a0→ Repeating entries.'),
      findsOneWidget,
    );

    final undo = find.ancestor(
      of: find.text('Undo'),
      matching: find.byType(TextButton),
    );
    expect(undo, findsOneWidget);
    expect(
      tester.getSemantics(undo),
      isSemantics(
        label: 'Undo',
        isButton: true,
        hasTapAction: true,
        isFocusable: true,
        hasEnabledState: true,
        isEnabled: true,
      ),
    );
    final size = tester.getSize(undo);
    expect(size.height, greaterThanOrEqualTo(48), reason: 'a 48 dp target');
    expect(size.width, greaterThanOrEqualTo(48), reason: 'a 48 dp target');

    // No time limit with a screen reader on.
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget, reason: 'no time limit');
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
    expect(
      [for (final e in await entries(tester, app)) e.id],
      contains(id),
    );
    semantics.dispose();
  });

  testWidgets('"Deleted." is read out: the snack is a live region', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester, seed: coffee);
    await delete(tester, 'tl-row-entry-1');
    expect(
      tester.getSemantics(find.text('Deleted.')),
      isSemantics(isLiveRegion: true),
    );
    semantics.dispose();
  });

  testWidgets('a second delete says so in place of the first: only the latest '
      'comes back', (tester) async {
    final app = await open(
      tester,
      seed: (app) async {
        await coffee(app);
        await app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: 4000,
          currency: 'THB',
          localDate: '2026-10-02',
          category: SpendCategory.transport,
          note: 'Taxi',
        );
      },
    );
    await delete(tester, 'tl-row-entry-1');
    await delete(tester, 'tl-row-entry-2');
    expect(find.text('Deleted.'), findsOneWidget, reason: 'one message');
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect([for (final e in await entries(tester, app)) e.note], ['Taxi']);
  });

  Future<void> coffeeAndTaxi(TestApp app) async {
    await coffee(app);
    await app.journal.addEntry(
      type: EntryType.spent,
      amountMinor: 4000,
      currency: 'THB',
      localDate: '2026-10-02',
      category: SpendCategory.transport,
      note: 'Taxi',
    );
  }

  Future<bool> keptForUndo(WidgetTester tester, TestApp app, String id) async =>
      (await tester.runAsync(() async {
        try {
          await app.journal.restoreEntry(id);
          return true;
        } on StateError {
          return false;
        }
      }))!;

  testWidgets('delete, Undo, delete again: the second message goes after 8 '
      'seconds and its record with it', (tester) async {
    final app = await open(tester, seed: coffeeAndTaxi);
    await delete(tester, 'tl-row-entry-1');
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(byId('tl-row-entry-1'), findsOneWidget);
    expect(find.text('Deleted.'), findsNothing);
    await delete(tester, 'tl-row-entry-2');
    expect(find.text('Deleted.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(find.text('Deleted.'), findsNothing, reason: 'its time was up');
    expect(find.text('Undo'), findsNothing);
    expect(await keptForUndo(tester, app, 'entry-2'), isFalse);
    expect([for (final e in await entries(tester, app)) e.note], ['Coffee']);
  });

  testWidgets('flow 10 on the staging build (no page transitions): delete, '
      'Undo, delete again, and the second message goes by itself', (
    tester,
  ) async {
    final app = await open(
      tester,
      seed: coffee,
      config: const AppConfig(flavor: Flavor.staging, disableAnimations: true),
    );
    await delete(tester, 'tl-row-entry-1');
    expect(byId('tl-empty-add'), findsOneWidget);
    expect(find.text('Deleted.'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(byId('tl-row-entry-1'), findsOneWidget, reason: 'back');
    await delete(tester, 'tl-row-entry-1');
    expect(byId('tl-empty-add'), findsOneWidget);
    expect(find.text('Deleted.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(find.text('Deleted.'), findsNothing, reason: 'its 8 seconds are over');
    expect(await keptForUndo(tester, app, 'entry-1'), isFalse);
  });

  testWidgets('a message replaced by the next one closes, and its record '
      'goes', (tester) async {
    final app = await open(tester, seed: coffeeAndTaxi);
    await delete(tester, 'tl-row-entry-1');
    await delete(tester, 'tl-row-entry-2');
    await tester.pumpAndSettle();
    expect(find.text('Deleted.'), findsOneWidget, reason: 'the second only');
    expect(await keptForUndo(tester, app, 'entry-1'), isFalse);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(find.text('Deleted.'), findsNothing);
  });

  testWidgets('a save deleted from its goal: "Deleted." shows there, and Undo '
      "puts it back in the goal's list and rainbow", (tester) async {
    final app = await open(
      tester,
      location: GoalRoutes.detail('goal-1'),
      seed: (app) async {
        await app.journal.putGoal(
          Goal(id: 'goal-1', name: 'Bike', targetMinor: 100000, createdAt: t, updatedAt: t),
        );
        await app.journal.addEntry(
          type: EntryType.saved,
          amountMinor: 30000,
          currency: 'THB',
          localDate: '2026-10-01',
          note: 'Coins',
        );
      },
    );
    Future<int> progress() async => (await tester.runAsync(
      () async => app.journal.goalProgress((await app.journal.goal('goal-1'))!),
    ))!;
    await delete(tester, 'goal-save-entry-1');
    tester.expectScreen('goal-screen');
    expect(byId('goal-save-entry-1'), findsNothing);
    expect(await progress(), 0);
    expect(find.text('Deleted.'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(byId('goal-save-entry-1'), findsOneWidget);
    expect(await progress(), 30000);
    expect((await entries(tester, app)).single.goalId, 'goal-1');
  });

  testWidgets("money taken out, deleted: if its goal has less by Undo, it says "
      'so and the money stays in', (tester) async {
    final app = await open(
      tester,
      seed: (app) async {
        await app.journal.putGoal(
          Goal(id: 'goal-1', name: 'Bike', targetMinor: 100000, createdAt: t, updatedAt: t),
        );
        await app.journal.addEntry(
          type: EntryType.saved,
          amountMinor: 30000,
          currency: 'THB',
          localDate: '2026-10-01',
        );
        await app.journal.takeOut(
          goalId: 'goal-1',
          amountMinor: 20000,
          currency: 'THB',
          localDate: '2026-10-02',
        );
      },
    );
    await tester.tapId('tl-row-entry-2');
    await tester.tapId('takeout-delete');
    expect(find.text('Deleted.'), findsOneWidget);
    // Meanwhile, the save is lowered below what was taken out.
    await tester.runAsync(() async {
      final save = (await app.journal.entry('entry-1'))!;
      await app.journal.updateEntry(save.copyWith(amountMinor: 10000));
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text("That's more than you've saved for this goal"), findsOneWidget);
    expect(
      [for (final e in await entries(tester, app)) e.type],
      [EntryType.saved],
      reason: 'the take-out stays deleted',
    );
  });

  testWidgets('the sheet\'s other ways out leave the entry and say nothing', (
    tester,
  ) async {
    final app = await open(tester, seed: coffee);
    await tester.tapId('tl-row-entry-1');
    expect(find.byType(EntrySheet), findsOneWidget);
    await tester.tapId('add-back');
    expect(find.text('Deleted.'), findsNothing);
    expect(await entries(tester, app), hasLength(1));
  });

  group('with a keyboard (F-UNDO-1)', () {
    Finder undo() =>
        find.ancestor(of: find.text('Undo'), matching: find.byType(TextButton));

    testWidgets('"Deleted." stays, with the focus on Undo; Enter puts the '
        'entry back, and the focus on its row', (tester) async {
      final app = await open(tester, seed: coffeeAndTaxi);
      await tester.tapId('tl-row-entry-1');
      await tester.pressId('edit-delete');
      expect(find.text('Deleted.'), findsOneWidget);
      expect(tester.focusIn(undo()), isTrue);
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsOneWidget, reason: 'no time limit');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(await entries(tester, app), hasLength(2));
      expect(tester.focusIn(byId('tl-row-entry-1')), isTrue);
    });

    testWidgets('for a screen reader too, the focused Undo is a button '
        'saying "Undo", focused (UT-3)', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester, seed: coffeeAndTaxi);
      await tester.tapId('tl-row-entry-1');
      await tester.pressId('edit-delete');
      expect(find.text('Deleted.'), findsOneWidget);
      expect(tester.focusIn(undo()), isTrue);
      final node = tester.getSemantics(undo()).getSemanticsData();
      expect(node.label, 'Undo');
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.flagsCollection.isFocused, Tristate.isTrue);
      expect(node.hasAction(SemanticsAction.tap), isTrue);
      semantics.dispose();
    });

    testWidgets('Escape: the focus on the row now in its place', (
      tester,
    ) async {
      await open(tester, seed: coffeeAndTaxi);
      // Taxi (today) is above Coffee.
      await tester.tapId('tl-row-entry-2');
      await tester.pressId('edit-delete');
      expect(find.text('Deleted.'), findsOneWidget);
      expect(tester.focusIn(undo()), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Deleted.'), findsNothing);
      expect(tester.focusIn(byId('tl-row-entry-1')), isTrue);
    });

    testWidgets('Escape after the last row: the focus on the one above', (
      tester,
    ) async {
      await open(tester, seed: coffeeAndTaxi);
      await tester.tapId('tl-row-entry-1');
      await tester.pressId('edit-delete');
      expect(find.text('Deleted.'), findsOneWidget);
      expect(tester.focusIn(undo()), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.focusIn(byId('tl-row-entry-2')), isTrue);
    });

    testWidgets('Escape after the only row: the focus on Add', (tester) async {
      await open(tester, seed: coffee);
      await tester.tapId('tl-row-entry-1');
      await tester.pressId('edit-delete');
      expect(find.text('Deleted.'), findsOneWidget);
      expect(tester.focusIn(undo()), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.focusIn(byId('tl-empty-add')), isTrue);
    });

    /// The id of the TestId around what has the focus, or null.
    String? focusedId() {
      String? id;
      final at = FocusManager.instance.primaryFocus?.context;
      at?.visitAncestorElements((e) {
        final w = e.widget;
        if (w is TestId) id = w.id;
        return id == null;
      });
      return id;
    }

    Future<Finder> deleteOnlyRowByKeys(WidgetTester tester) async {
      await open(tester, seed: coffee);
      await tester.tapId('tl-row-entry-1');
      await tester.pressId('edit-delete');
      final undo = find.ancestor(
        of: find.text('Undo'),
        matching: find.byType(TextButton),
      );
      expect(tester.focusIn(undo), isTrue);
      return undo;
    }

    testWidgets('Shift+Tab out of it after the only row: it closes, and the '
        'focus is on Add, which it no longer covers', (tester) async {
      await deleteOnlyRowByKeys(tester);
      expect(find.text('Deleted.'), findsOneWidget, reason: 'shown');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(find.text('Deleted.'), findsNothing, reason: 'closed');
      expect(find.byType(SnackBar), findsNothing);
      expect(focusedId(), 'tl-empty-add');
      // Uncovered: hit at its centre, by nothing over it.
      expect(byId('tl-empty-add').hitTestable(), findsOneWidget);
    });

    testWidgets('Tab out of it after the only row: it closes, and wherever '
        'Tab goes is uncovered', (tester) async {
      await deleteOnlyRowByKeys(tester);
      expect(find.text('Deleted.'), findsOneWidget, reason: 'shown');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(find.text('Deleted.'), findsNothing, reason: 'closed');
      expect(find.byType(SnackBar), findsNothing);
      final id = focusedId();
      expect(id, isNotNull, reason: 'focus on a control');
      expect(byId(id!).hitTestable(), findsOneWidget, reason: 'Tab went to $id');
      // The message is the last thing on the screen, so Tab goes on from it
      // (to the tab bar), not back up to Add.
      expect(id, 'tab-home', reason: 'Tab went to $id');
    });
  });
}
