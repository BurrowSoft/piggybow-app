import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/backup/backup_snapshot.dart' show JournalSnapshot;
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/features/pig/pig_view.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/pig/milestones.dart';
import 'package:piggybow/pig/pig_mood.dart';
import 'package:piggybow/repeat/repeat.dart' show RepeatSchedule;

import 'helpers.dart';

/// Feature 31, gentle milestones, in the journal and on Home: each shows
/// once, the first time Home is on screen after it's reached (from Home's
/// +, another tab, Add again or a goal's screen), for the person's own
/// entries only; a journal's first check (an upgrade, a new install, a
/// restore from an older backup) is quiet, and a restore never shows one
/// again.
void main() {
  const zone = 'Asia/Bangkok';
  final today = DateTime(2026, 10, 2);

  test('every milestone line has its own text', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    final texts = {
      for (final m in Milestone.values) m: pigLineText(l10n, m.lineKey),
    };
    expect(texts.values.toSet(), hasLength(Milestone.values.length));
    expect(texts.values, isNot(contains(l10n.pigCalm1)));
    expect(texts[Milestone.notes100], "Your 100th entry. That's a habit.");
  });

  group('the journal', () {
    late MovableClock clock;
    late JournalStore store;
    var ids = 0;

    setUp(() async {
      ids = 0;
      clock = MovableClock(DateTime.utc(2026, 10, 2, 5));
      store = await JournalStore.inMemory(clock: clock, newId: () => 'e${++ids}');
      await store.setCurrency('THB');
    });

    tearDown(() => store.close());

    Future<Entry> spend({String day = '2026-10-02'}) => store.addEntry(
      type: EntryType.spent,
      amountMinor: 500,
      currency: 'THB',
      localDate: day,
      category: SpendCategory.food,
    );

    Future<Milestone?> check({bool show = true, DateTime? on}) =>
        store.celebrateMilestones(show: show, today: on ?? today, zone: zone);

    test('nothing checked yet: null; the first check is quiet, Home on '
        'screen or not', () async {
      for (var i = 0; i < 12; i++) {
        await spend();
      }
      expect(await store.milestones(), isNull);
      expect(await check(show: false), isNull);
      expect(await store.milestones(), {Milestone.notes10});
    });

    test('the 10th entry waits while Home is away, shows once when it is on '
        'screen, and never again', () async {
      await check();
      for (var i = 0; i < 10; i++) {
        await spend();
      }
      expect(await check(show: false), isNull, reason: 'Home not on screen');
      expect(await store.milestones(), isEmpty, reason: 'still waiting');
      expect(await check(), Milestone.notes10);
      expect(await store.milestones(), {Milestone.notes10});
      expect(await check(), isNull);
      // Back to 9, then 10 again: never twice.
      await store.deleteEntry('e10');
      await spend();
      expect(await check(), isNull);
    });

    test("a repeat's entries don't count: only the person's own", () async {
      // A monthly spend made on 1 January: by October, its repeat added nine
      // more, on their own.
      clock.now = DateTime.utc(2026, 1, 1, 5);
      await check(on: DateTime(2026, 1, 1));
      await store.addEntry(
        type: EntryType.spent,
        amountMinor: 500,
        currency: 'THB',
        localDate: '2026-01-01',
        category: SpendCategory.home,
        repeat: const RepeatSchedule.monthly(1),
        today: '2026-01-01',
      );
      clock.now = DateTime.utc(2026, 10, 2, 5);
      expect(await store.catchUpRepeats(today: '2026-10-02'), hasLength(9));
      // A month has passed since the first entry: that one shows first.
      expect(await check(), Milestone.oneMonth);
      // The person's own 2nd to 9th: no count yet; their 10th: one.
      for (var i = 2; i < 10; i++) {
        await spend();
        expect(await check(), isNull, reason: 'own entry $i');
      }
      await spend();
      expect(await check(), Milestone.notes10);
    });

    test('a restore brings the celebrated ones back: none shows again', () async {
      await check();
      for (var i = 0; i < 10; i++) {
        await spend();
      }
      expect(await check(), Milestone.notes10);
      final backup = await store.snapshot();
      expect(backup.settings['milestones'], ['notes_10']);
      final other = await JournalStore.inMemory(
        clock: clock,
        newId: () => 'o${++ids}',
      );
      addTearDown(other.close);
      await other.replaceWith(backup);
      expect(await other.milestones(), {Milestone.notes10});
      await other.deleteEntry('e10');
      await other.addEntry(
        type: EntryType.spent,
        amountMinor: 500,
        currency: 'THB',
        localDate: '2026-10-02',
        category: SpendCategory.food,
      );
      expect(
        await other.celebrateMilestones(show: true, today: today, zone: zone),
        isNull,
      );
    });

    test('a restore of a backup from before milestones: what it holds passes '
        'quietly', () async {
      for (var i = 0; i < 12; i++) {
        await spend();
      }
      final old = await store.snapshot();
      final settings = {...old.settings}..remove('milestones');
      final other = await JournalStore.inMemory(clock: clock);
      addTearDown(other.close);
      await other.celebrateMilestones(show: true, today: today, zone: zone);
      await other.replaceWith(
        JournalSnapshot(
          entries: old.entries,
          goals: old.goals,
          categories: old.categories,
          repeats: old.repeats,
          settings: settings,
        ),
      );
      expect(await other.milestones(), isNull, reason: 'it travels: replaced');
      expect(
        await other.celebrateMilestones(show: true, today: today, zone: zone),
        isNull,
      );
      expect(await other.milestones(), {Milestone.notes10});
    });

    test('a goal reached by an Add keeps only that Add\'s milestones back: '
        'a month that comes due later, with no new Add, still shows', () async {
      clock.now = DateTime.utc(2026, 9, 1, 5);
      await check(on: DateTime(2026, 9, 1));
      final t = DateTime.utc(2026, 8, 20);
      await store.putGoal(
        Goal(id: 'g1', name: 'Bike', targetMinor: 500, createdAt: t, updatedAt: t),
      );
      // The first save, and it reaches Bike: the goal's line, not the first
      // save's, which is kept as shown.
      await store.addEntry(
        type: EntryType.saved,
        amountMinor: 500,
        currency: 'THB',
        localDate: '2026-09-01',
      );
      expect(await check(on: DateTime(2026, 9, 1)), isNull);
      expect(await store.milestones(), contains(Milestone.firstSave));
      // A month on, with no Add since: the month is its own, and shows.
      expect(await check(on: DateTime(2026, 10, 1)), Milestone.oneMonth);
    });

    Future<void> firstSaveInto({required int start}) async {
      final t = DateTime.utc(2026, 9, 20);
      await store.putGoal(
        Goal(
          id: 'g1',
          name: 'Bike',
          targetMinor: 10000,
          startMinor: start,
          createdAt: t,
          updatedAt: t,
        ),
      );
      await store.addEntry(
        type: EntryType.saved,
        amountMinor: 500,
        currency: 'THB',
        localDate: '2026-10-02',
      );
      expect((await store.entries()).single.goalId, 'g1');
    }

    test('the first save into a goal that already had money in it: counted '
        'as shown, and never shown', () async {
      await check();
      await firstSaveInto(start: 2000);
      expect(await check(), isNull, reason: 'the rainbow had begun');
      expect(await store.milestones(), {Milestone.firstSave});
      expect(await check(), isNull);
    });

    test('the first save into a goal that had nothing in it: shown', () async {
      await check();
      await firstSaveInto(start: 0);
      expect(await check(), Milestone.firstSave);
      expect(await store.milestones(), {Milestone.firstSave});
    });

    test("a month since the first entry, once it's come", () async {
      clock.now = DateTime.utc(2026, 9, 1, 5);
      await check(on: DateTime(2026, 9, 1));
      await spend(day: '2026-09-01');
      expect(await check(on: DateTime(2026, 9, 30)), isNull);
      expect(await check(on: DateTime(2026, 10, 1)), Milestone.oneMonth);
      expect(await check(on: DateTime(2026, 10, 2)), isNull);
    });
  });

  group('on Home', () {
    PigMood face(WidgetTester tester) =>
        tester.widget<PigView>(find.byType(PigView)).mood;
    Finder line(String text) =>
        find.descendant(of: byId('home-pig-line'), matching: find.text(text));
    const tenth = 'Your 10th entry. A lovely start.';

    Future<TestApp> openHome(
      WidgetTester tester, {
      Clock? clock,
      Future<void> Function(TestApp)? seed,
    }) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
      addTearDown(tester.view.reset);
      final app = TestApp(clock: clock);
      await tester.runAsync(app.openJournal);
      if (seed != null) await tester.runAsync(() => seed(app));
      await app.pump(tester);
      await settle(tester);
      return app;
    }

    Future<void> spends(TestApp app, int n) async {
      for (var i = 0; i < n; i++) {
        await app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: 500,
          currency: 'THB',
          localDate: '2026-09-01',
          category: SpendCategory.food,
          feeling: Feeling.worthIt,
          note: 'Lunch $i',
        );
      }
    }

    Future<void> addSpend(WidgetTester tester, {String from = 'home-add'}) async {
      await tester.tapId(from);
      await tester.enterId('add-amount', '50');
      await tester.tapId('add-cat-food');
      await tester.tapId('add-submit');
      await settle(tester);
    }

    /// What main.dart does when the app goes to the background.
    Future<void> hide(WidgetTester tester, TestApp app) async {
      app.services.lastAdd.value = null;
      app.services.lastMilestone.value = null;
      await tester.pumpAndSettle();
    }

    testWidgets(
      "the 10th entry from Home's +: the delighted pig and its line once the "
      'sheet closes, for the visit; never again',
      (tester) async {
        final app = await openHome(tester, seed: (app) => spends(app, 9));
        tester.expectScreen('home-screen');
        expect(line(tenth), findsNothing, reason: 'the 9 before passed quietly');
        await addSpend(tester);
        expect(line(tenth), findsOneWidget);
        expect(face(tester), PigMood.delighted);
        expect(
          tester.getSemantics(byId('home-pig')),
          isSemantics(label: 'Your pig looks delighted.'),
        );
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(line(tenth), findsOneWidget, reason: 'for the visit');

        await hide(tester, app);
        expect(line(tenth), findsNothing);
        await addSpend(tester);
        expect(line(tenth), findsNothing);
        expect(line('Noted. Thanks for writing it down.'), findsOneWidget);
      },
    );

    testWidgets(
      'Add again crossing the 10th entry, on Timeline: the line on the next '
      'Home visit, once',
      (tester) async {
        final app = await openHome(tester, seed: (app) => spends(app, 9));
        await tester.tapId('tab-timeline');
        final row = (await tester.runAsync(app.journal.entries))!.first.id;
        await tester.revealId('tl-row-$row');
        await tester.longPress(byId('tl-row-$row'));
        await tester.pumpAndSettle();
        await tester.tapId('tl-repeat');
        await settle(tester);
        expect(find.text('Added again for today'), findsOneWidget);
        expect(
          await tester.runAsync(app.journal.milestones),
          isEmpty,
          reason: 'it waits for Home',
        );

        await tester.tapId('tab-home');
        await settle(tester);
        expect(line(tenth), findsOneWidget);
        expect(face(tester), PigMood.delighted);
        expect(
          await tester.runAsync(app.journal.milestones),
          {Milestone.notes10},
        );

        // The next visit: gone, and it never comes back.
        await hide(tester, app);
        await tester.tapId('tab-timeline');
        await tester.tapId('tab-home');
        await settle(tester);
        expect(line(tenth), findsNothing);
      },
    );

    testWidgets('an Add from Timeline crossing the 10th entry: on Home after', (
      tester,
    ) async {
      await openHome(tester, seed: (app) => spends(app, 9));
      await tester.tapId('tab-timeline');
      await addSpend(tester, from: 'tl-add');
      await tester.tapId('tab-home');
      await settle(tester);
      expect(line(tenth), findsOneWidget);
    });

    testWidgets('the first save: its own line', (tester) async {
      await openHome(tester);
      await tester.tapId('home-add');
      await tester.tapId('add-seg-saved');
      await tester.enterId('add-amount', '20');
      await tester.tapId('add-submit');
      await settle(tester);
      expect(line('Your first save. Your rainbow has begun.'), findsOneWidget);
      expect(face(tester), PigMood.delighted);
    });

    testWidgets(
      'the first save into a goal that already had money in it: the usual '
      'line for a save, not the rainbow beginning',
      (tester) async {
        final app = await openHome(
          tester,
          seed: (app) async {
            final t = DateTime.utc(2026, 9, 20);
            await app.journal.putGoal(
              Goal(
                id: 'g1',
                name: 'Bike',
                targetMinor: 10000,
                startMinor: 1000,
                createdAt: t,
                updatedAt: t,
              ),
            );
          },
        );
        await tester.tapId('home-add');
        await tester.tapId('add-seg-saved');
        // 10 % to 15 %: no band of the rainbow crossed, so no band's line.
        await tester.enterId('add-amount', '5');
        await tester.tapId('add-submit');
        await settle(tester);
        expect(line('Into the rainbow it goes!'), findsOneWidget);
        expect(line('Your first save. Your rainbow has begun.'), findsNothing);
        expect(
          await tester.runAsync(app.journal.milestones),
          contains(Milestone.firstSave),
          reason: 'counted as shown',
        );
      },
    );

    testWidgets("the first save that also reaches a goal: the goal's line, "
        'and the first save never shows after', (tester) async {
      final app = await openHome(
        tester,
        seed: (app) async {
          final t = DateTime.utc(2026, 9, 20);
          await app.journal.putGoal(
            Goal(
              id: 'g1',
              name: 'Bike',
              targetMinor: 2000,
              createdAt: t,
              updatedAt: t,
            ),
          );
        },
      );
      const firstSave = 'Your first save. Your rainbow has begun.';
      await tester.tapId('home-add');
      await tester.tapId('add-seg-saved');
      await tester.enterId('add-amount', '20');
      await tester.tapId('add-submit');
      await settle(tester);
      // The goal's own celebration first, then Home.
      expect(find.text('You did it!'), findsOneWidget);
      await tester.tapId('goal-done-close');
      await settle(tester);
      expect(line('You reached Bike!'), findsOneWidget);
      expect(line(firstSave), findsNothing);
      expect(
        await tester.runAsync(app.journal.milestones),
        contains(Milestone.firstSave),
        reason: 'kept as shown, so it never comes later out of place',
      );
      // Another visit: still not.
      await hide(tester, app);
      await tester.tapId('tab-timeline');
      await tester.tapId('tab-home');
      await settle(tester);
      expect(line(firstSave), findsNothing);
    });

    testWidgets('a month since the first entry: on Home, at its read', (
      tester,
    ) async {
      final clock = MovableClock(DateTime.utc(2026, 9, 1, 5));
      await openHome(
        tester,
        clock: clock,
        seed: (app) async {
          // Checked on 1 September, when the first entry was added.
          await app.journal.celebrateMilestones(
            show: true,
            today: DateTime(2026, 9, 1),
            zone: zone,
          );
          await spends(app, 1);
          clock.now = DateTime.utc(2026, 10, 2, 1, 30);
        },
      );
      expect(line('A whole month of noting. Thank you.'), findsOneWidget);
      expect(face(tester), PigMood.delighted);
    });

    testWidgets('a restore never shows one', (tester) async {
      await openHome(
        tester,
        seed: (app) async {
          // Another phone's journal: 10 notes, the 10th celebrated there.
          var n = 0;
          final there = await JournalStore.inMemory(
            clock: app.clock,
            newId: () => 'there-${++n}',
          );
          await there.setCurrency('THB');
          await there.celebrateMilestones(show: true, today: today, zone: zone);
          for (var i = 0; i < 10; i++) {
            await there.addEntry(
              type: EntryType.spent,
              amountMinor: 500,
              currency: 'THB',
              localDate: '2026-09-01',
              category: SpendCategory.food,
            );
          }
          await there.celebrateMilestones(show: true, today: today, zone: zone);
          final backup = await there.snapshot();
          await there.close();
          await app.journal.replaceWith(backup);
          // Back to 9 here.
          await app.journal.deleteEntry((await app.journal.entries()).first.id);
        },
      );
      tester.expectScreen('home-screen');
      expect(line(tenth), findsNothing);
      await addSpend(tester);
      expect(line(tenth), findsNothing);
      expect(line('Noted. Thanks for writing it down.'), findsOneWidget);
    });
  });
}

/// A few frames for the journal to answer and Home to read again.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pumpAndSettle();
}
