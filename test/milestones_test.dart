import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/backup/backup_snapshot.dart' show JournalSnapshot;
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/features/pig/pig_view.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/pig/milestones.dart';
import 'package:piggybow/pig/pig_mood.dart';
import 'package:piggybow/repeat/repeat.dart' show RepeatSchedule;

import 'helpers.dart';

/// Feature 31, gentle milestones, in the journal and on Home: each fires
/// once, for the person's own entries only, never again after a restore;
/// Home's pig is delighted and says so for the visit.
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
    expect(texts[Milestone.notes100], "Your 100th note. That's a habit.");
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

    /// An Add as the Add sheet makes it: the entry, then the check.
    Future<Milestone?> add() async {
      final e = await spend();
      return store.celebrateMilestones(added: e.id, today: today, zone: zone);
    }

    test('nothing checked yet: null; the first read checks quietly', () async {
      expect(await store.milestones(), isNull);
      expect(await store.celebrateMilestones(today: today, zone: zone), isNull);
      expect(await store.milestones(), isEmpty);
    });

    test('the 10th Add fires, once', () async {
      await store.celebrateMilestones(today: today, zone: zone);
      for (var i = 1; i < 10; i++) {
        expect(await add(), isNull, reason: 'entry $i');
      }
      expect(await add(), Milestone.notes10);
      expect(await store.milestones(), {Milestone.notes10});
      expect(await add(), isNull);
      // Back to 9, then 10 again: never twice.
      await store.deleteEntry('e11');
      await store.deleteEntry('e10');
      expect(await add(), isNull);
    });

    test("a repeat's entries don't count: only the person's own", () async {
      // A monthly spend made on 1 January: by October, its repeat added nine
      // more, on their own.
      clock.now = DateTime.utc(2026, 1, 1, 5);
      await store.celebrateMilestones(today: DateTime(2026, 1, 1), zone: zone);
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
      final made = await store.catchUpRepeats(today: '2026-10-02');
      expect(made, hasLength(9));
      // The person's own 2nd to 9th: no milestone; their 10th: one.
      for (var i = 2; i < 10; i++) {
        expect(await add(), isNull, reason: 'own entry $i');
      }
      expect(await add(), Milestone.notes10);
    });

    test('a restore brings the celebrated ones back: none fires again', () async {
      await store.celebrateMilestones(today: today, zone: zone);
      for (var i = 0; i < 10; i++) {
        await add();
      }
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
      final e = await other.addEntry(
        type: EntryType.spent,
        amountMinor: 500,
        currency: 'THB',
        localDate: '2026-10-02',
        category: SpendCategory.food,
      );
      expect(
        await other.celebrateMilestones(added: e.id, today: today, zone: zone),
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
      await other.celebrateMilestones(today: today, zone: zone);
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
      expect(await other.celebrateMilestones(today: today, zone: zone), isNull);
      expect(await other.milestones(), {Milestone.notes10});
    });

    test("a month since the first entry, at a read once it's come", () async {
      clock.now = DateTime.utc(2026, 9, 1, 5);
      await store.celebrateMilestones(today: DateTime(2026, 9, 1), zone: zone);
      await spend(day: '2026-09-01');
      expect(
        await store.celebrateMilestones(today: DateTime(2026, 9, 30), zone: zone),
        isNull,
      );
      expect(
        await store.celebrateMilestones(today: DateTime(2026, 10, 1), zone: zone),
        Milestone.oneMonth,
      );
      expect(
        await store.celebrateMilestones(today: DateTime(2026, 10, 2), zone: zone),
        isNull,
      );
    });
  });

  group('on Home', () {
    PigMood face(WidgetTester tester) =>
        tester.widget<PigView>(find.byType(PigView)).mood;
    Finder line(String text) =>
        find.descendant(of: byId('home-pig-line'), matching: find.text(text));
    const tenth = "Your 10th note! You're getting the hang of it.";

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
      for (var i = 0; i < 40 && byId('home-pig-line').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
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
        );
      }
    }

    Future<void> addSpend(WidgetTester tester) async {
      await tester.tapId('home-add');
      await tester.enterId('add-amount', '50');
      await tester.tapId('add-cat-food');
      await tester.tapId('add-submit');
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
    }

    /// What main.dart does when the app goes to the background.
    Future<void> hide(WidgetTester tester, TestApp app) async {
      app.services.lastAdd.value = null;
      app.services.lastMilestone.value = null;
      await tester.pumpAndSettle();
    }

    testWidgets(
      'the 10th note: the delighted pig and its line, for the visit; never '
      'again',
      (tester) async {
        final app = await openHome(tester, seed: (app) => spends(app, 9));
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

    testWidgets('the first save: its own line', (tester) async {
      await openHome(tester);
      await tester.tapId('home-add');
      await tester.tapId('add-seg-saved');
      await tester.enterId('add-amount', '20');
      await tester.tapId('add-submit');
      await tester.pumpAndSettle();
      expect(line("Your first save! That's a lovely start."), findsOneWidget);
      expect(face(tester), PigMood.delighted);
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
            today: DateTime(2026, 9, 1),
            zone: zone,
          );
          await spends(app, 1);
          clock.now = DateTime.utc(2026, 10, 2, 1, 30);
        },
      );
      expect(
        line('One month since your first note. Thanks for keeping me company!'),
        findsOneWidget,
      );
      expect(face(tester), PigMood.delighted);
    });

    testWidgets('never after a restore', (tester) async {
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
          await there.celebrateMilestones(today: today, zone: zone);
          for (var i = 0; i < 10; i++) {
            final e = await there.addEntry(
              type: EntryType.spent,
              amountMinor: 500,
              currency: 'THB',
              localDate: '2026-09-01',
              category: SpendCategory.food,
            );
            await there.celebrateMilestones(added: e.id, today: today, zone: zone);
          }
          final backup = await there.snapshot();
          await there.close();
          await app.journal.replaceWith(backup);
          // Back to 9 here.
          await app.journal.deleteEntry((await app.journal.entries()).first.id);
        },
      );
      await addSpend(tester);
      expect(line(tenth), findsNothing);
      expect(line('Noted. Thanks for writing it down.'), findsOneWidget);
    });
  });
}
