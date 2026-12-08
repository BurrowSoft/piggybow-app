import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/features/pig/pig_view.dart' show pigLineText;
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/pig/pig_face.dart';
import 'package:piggybow/pig/pig_mood.dart';
import 'package:piggybow/summary/noted_days.dart';
import 'package:piggybow/summary/summary.dart' show PeriodKind, periodContaining;

import 'helpers.dart';

/// Feature 27, Nothing today: from 18:00 on a day with nothing noted, Home's
/// This week card offers "Nothing today". It notes the day with no money: it
/// counts in "You noted N days", the pig says it's a no-spend day, and Undo
/// takes it back. A spend added that day takes the mark away, and the day
/// stays noted by the spend. The marks travel in backups (backup_snapshot_test).
void main() {
  // Tests run on Friday 2 October 2026 in Bangkok (helpers.dart): this week
  // is Monday 28 September to Sunday 4 October.
  final t = DateTime.utc(2026, 10, 1);
  Entry entry(String day, {EntryType type = EntryType.spent, bool auto = false}) =>
      Entry(
        id: '$day-${type.id}-$auto',
        type: type,
        amountMinor: 500,
        currency: 'THB',
        localDate: day,
        createdAt: t,
        updatedAt: t,
        category: type == EntryType.spent ? SpendCategory.food : null,
        repeatId: auto ? 'r1' : null,
        auto: auto,
      );

  group('the rule', () {
    bool offers(int hour, {List<Entry> entries = const [], Set<String> marked = const {}}) =>
        offersNothingToday(
          localHour: hour,
          today: '2026-10-02',
          entries: entries,
          nothingDays: marked,
        );

    test('from 18:00 on the phone, to the end of the day', () {
      expect(nothingTodayFrom, 18);
      for (final h in [0, 8, 12, 17]) {
        expect(offers(h), isFalse, reason: '$h:00');
      }
      for (final h in [18, 19, 22, 23]) {
        expect(offers(h), isTrue, reason: '$h:00');
      }
    });

    test('never on a day with an entry, a save or a repeat\'s included', () {
      expect(offers(19, entries: [entry('2026-10-02')]), isFalse);
      expect(
        offers(19, entries: [entry('2026-10-02', type: EntryType.saved)]),
        isFalse,
      );
      expect(offers(19, entries: [entry('2026-10-02', auto: true)]), isFalse);
      expect(
        offers(19, entries: [entry('2026-10-01')]),
        isTrue,
        reason: "yesterday's entries are yesterday's",
      );
    });

    test('never twice: not on a day already noted that way', () {
      expect(offers(19, marked: {'2026-10-02'}), isFalse);
      expect(offers(19, marked: {'2026-10-01'}), isTrue);
    });

    test('a day noted "Nothing today" counts in You noted N days, once', () {
      final week = periodContaining(PeriodKind.week, '2026-10-02');
      expect(ownNotedDays([entry('2026-09-28')], week, nothingDays: ['2026-10-02']), 2);
      expect(
        ownNotedDays([entry('2026-10-02')], week, nothingDays: ['2026-10-02']),
        1,
        reason: 'a day is one day',
      );
      expect(
        ownNotedDays(const [], week, nothingDays: ['2026-09-27', '2026-10-05']),
        0,
        reason: 'this week only',
      );
      expect(ownNotedDays([entry('2026-09-28')], week), 1, reason: 'none by default');
    });

    group('the pig', () {
      const sleepy = PigState(PigMood.sleepy, 'pigSleepy2');
      const happy = PigState(PigMood.happy, 'pigHappySave');
      const band = PigState(PigMood.delighted, 'pigDelightedBand', {'band': 1});

      test('says it was a no-spend day, at least calm', () {
        expect(
          pigOnNothingDay(sleepy, marked: true),
          const PigState(PigMood.calm, 'pigNothingToday'),
        );
        expect(
          pigOnNothingDay(happy, marked: true),
          const PigState(PigMood.happy, 'pigNothingToday'),
        );
      });

      test('not marked: as it was', () {
        expect(pigOnNothingDay(sleepy, marked: false), sleepy);
      });

      test('a band or the goal just reached keeps its own line', () {
        expect(pigOnNothingDay(band, marked: true), band);
      });

      test('the line as written', () {
        expect(
          pigLineText(lookupAppLocalizations(const Locale('en')), 'pigNothingToday'),
          'A no-spend day. Nice and calm.',
        );
      });

      test('at night, the night pig; just after an Add, its reaction', () {
        expect(
          homePig(happy, night: true, lastAdd: null, nothingToday: true),
          const PigShown(PigMood.sleepy, 'homeNightLine'),
        );
        expect(
          homePig(happy, night: false, lastAdd: PigReaction.save, nothingToday: true)
              .lineKey,
          'pigAfterSave',
        );
        expect(
          homePig(sleepy, night: false, lastAdd: null, nothingToday: true),
          const PigShown(PigMood.calm, 'pigNothingToday'),
        );
      });
    });
  });

  group('the journal', () {
    late JournalStore store;
    var ids = 0;

    setUp(() async {
      ids = 0;
      store = await JournalStore.inMemory(
        clock: Clock(fixed: DateTime.utc(2026, 10, 2, 12)),
        newId: () => 'e${++ids}',
      );
      await store.setCurrency('THB');
    });

    tearDown(() => store.close());

    Future<Entry> add(String day, {EntryType type = EntryType.spent}) =>
        store.addEntry(
          type: type,
          amountMinor: 500,
          currency: 'THB',
          localDate: day,
          category: type == EntryType.spent ? SpendCategory.food : null,
        );

    test('marks a day, once, and Undo takes it back', () async {
      await store.markNothingDay('2026-10-02');
      await store.markNothingDay('2026-10-02');
      await store.markNothingDay('2026-09-29');
      expect(await store.nothingDays(), {'2026-09-29', '2026-10-02'});
      await store.unmarkNothingDay('2026-10-02');
      expect(await store.nothingDays(), {'2026-09-29'});
      expect(
        () => store.markNothingDay('2026-02-30'),
        throwsArgumentError,
        reason: 'a real day only',
      );
    });

    test('a spend added that day takes the mark away; the day stays noted', () async {
      await store.markNothingDay('2026-10-02');
      await store.markNothingDay('2026-10-01');
      await add('2026-10-02');
      expect(await store.nothingDays(), {'2026-10-01'}, reason: 'that day only');
      final week = periodContaining(PeriodKind.week, '2026-10-02');
      expect(
        ownNotedDays(
          await store.entries(),
          week,
          nothingDays: await store.nothingDays(),
        ),
        2,
        reason: 'the spend notes the day now',
      );
    });

    test('a save keeps the mark: still a day with nothing spent', () async {
      await store.markNothingDay('2026-10-02');
      await add('2026-10-02', type: EntryType.saved);
      expect(await store.nothingDays(), {'2026-10-02'});
    });

    test('an edit that makes a spend on a marked day takes the mark away', () async {
      final save = await add('2026-10-02', type: EntryType.saved);
      final spend = await add('2026-09-30');
      await store.markNothingDay('2026-10-02');
      await store.markNothingDay('2026-09-29');
      // A spend moved to a marked day.
      await store.updateEntry(spend.copyWith(localDate: '2026-09-29'));
      expect(await store.nothingDays(), {'2026-10-02'});
      // A save there made a spend.
      await store.updateEntry(
        save.copyWith(type: EntryType.spent, category: SpendCategory.food),
      );
      expect(await store.nothingDays(), isEmpty);
    });

    test("a spend put back by a delete's Undo takes the mark away; a save "
        'put back keeps it', () async {
      final spend = await add('2026-10-02');
      final save = await add('2026-10-01', type: EntryType.saved);
      await store.deleteEntry(spend.id);
      await store.deleteEntry(save.id);
      await store.markNothingDay('2026-10-02');
      await store.markNothingDay('2026-10-01');
      await store.restoreEntry(save.id);
      expect(await store.nothingDays(), {'2026-10-01', '2026-10-02'});
      await store.restoreEntry(spend.id);
      expect(await store.nothingDays(), {'2026-10-01'});
    });

    test('Delete everything erases the marks with the rest', () async {
      await store.markNothingDay('2026-10-02');
      await store.wipe();
      expect(await store.nothingDays(), isEmpty);
    });

    test('a backup carries the marks, and a restore brings them back', () async {
      await store.markNothingDay('2026-10-01');
      final backup = await store.snapshot();
      expect(backup.settings['nothing_days'], ['2026-10-01']);
      final other = await JournalStore.inMemory(clock: Clock(fixed: DateTime.utc(2026, 10, 3)));
      addTearDown(other.close);
      await other.markNothingDay('2026-09-28');
      await other.replaceWith(backup);
      expect(await other.nothingDays(), {'2026-10-01'});
    });
  });

  group('on Home', () {
    /// Friday 2 October 2026 at [time] in Bangkok.
    DateTime at(String time) => DateTime.parse('2026-10-02T$time:00+07:00');

    Future<TestApp> openHome(
      WidgetTester tester, {
      required Clock clock,
      Future<void> Function(TestApp)? seed,
    }) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
      addTearDown(tester.view.reset);
      final app = TestApp(clock: clock);
      await tester.runAsync(app.openJournal);
      await tester.runAsync(() async {
        // Monday's spend and Wednesday's save: two days noted, the pig happy
        // (the save pick met).
        await app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: 500,
          currency: 'THB',
          localDate: '2026-09-28',
          category: SpendCategory.food,
          feeling: Feeling.worthIt,
        );
        await app.journal.addEntry(
          type: EntryType.saved,
          amountMinor: 1000,
          currency: 'THB',
          localDate: '2026-09-30',
        );
        await app.journal.answerReminderOffer();
        await seed?.call(app);
      });
      await app.pump(tester);
      for (var i = 0; i < 40 && byId('home-week').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      return app;
    }

    /// A few frames for the journal to answer and Home to read again.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
    }

    Finder button() => byId('home-week-nothing');
    Finder line(String text) =>
        find.descendant(of: byId('home-pig-line'), matching: find.text(text));
    const noSpend = 'A no-spend day. Nice and calm.';

    testWidgets('before 18:00: no button', (tester) async {
      await openHome(tester, clock: Clock(fixed: at('17:59')));
      expect(byId('home-week'), findsOneWidget);
      expect(button(), findsNothing);
    });

    testWidgets(
      'from 18:00: Nothing today notes the day; the pig says so; Undo takes it '
      'back',
      (tester) async {
        final app = await openHome(tester, clock: Clock(fixed: at('19:00')));
        expect(button(), findsOneWidget);
        expect(find.text('Nothing today'), findsOneWidget);
        expect(find.text('You noted 2 days this week'), findsOneWidget);
        expect(line('You put something aside this week. Lovely!'), findsOneWidget);

        await tester.tapId('home-week-nothing');
        await settle(tester);
        expect(await tester.runAsync(app.journal.nothingDays), {'2026-10-02'});
        expect(button(), findsNothing, reason: 'not twice');
        expect(find.text('You noted 3 days this week'), findsOneWidget);
        expect(line(noSpend), findsOneWidget);
        expect(find.text('Noted: a no-spend day.'), findsOneWidget);

        await tester.tap(find.text('Undo'));
        await settle(tester);
        expect(await tester.runAsync(app.journal.nothingDays), isEmpty);
        expect(button(), findsOneWidget);
        expect(find.text('You noted 2 days this week'), findsOneWidget);
        expect(line(noSpend), findsNothing);
      },
    );

    testWidgets('by touch, "Noted" and its Undo go after 8 s, and the day '
        'stays noted (F-UNDO-1)', (tester) async {
      final app = await openHome(tester, clock: Clock(fixed: at('19:00')));
      await tester.tapId('home-week-nothing');
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsOneWidget, reason: 'still at 7 s');
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pumpAndSettle();
      expect(find.text('Noted: a no-spend day.'), findsNothing);
      expect(await tester.runAsync(app.journal.nothingDays), {'2026-10-02'});
    });

    group('with a keyboard (F-UNDO-1)', () {
      Finder undo() => find.ancestor(
        of: find.text('Undo'),
        matching: find.byType(TextButton),
      );

      testWidgets('"Noted" stays, with the focus on Undo; Enter takes the day '
          'back, and the focus goes back on Nothing today', (tester) async {
        final app = await openHome(tester, clock: Clock(fixed: at('19:00')));
        await tester.pressId('home-week-nothing');
        await settle(tester);
        expect(find.text('Noted: a no-spend day.'), findsOneWidget);
        expect(tester.focusIn(undo()), isTrue);
        await tester.pump(const Duration(minutes: 1));
        await tester.pumpAndSettle();
        expect(find.text('Undo'), findsOneWidget, reason: 'no time limit');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(tester);
        expect(await tester.runAsync(app.journal.nothingDays), isEmpty);
        expect(tester.focusIn(button()), isTrue);
      });

      testWidgets('Escape: the day stays noted, and the focus on Add', (
        tester,
      ) async {
        final app = await openHome(tester, clock: Clock(fixed: at('19:00')));
        await tester.pressId('home-week-nothing');
        await settle(tester);
        expect(find.text('Noted: a no-spend day.'), findsOneWidget);
        expect(tester.focusIn(undo()), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Noted: a no-spend day.'), findsNothing);
        expect(await tester.runAsync(app.journal.nothingDays), {'2026-10-02'});
        expect(tester.focusIn(byId('home-add')), isTrue);
      });
    });

    testWidgets('Home left open at 17:59: at 18:00 its own read brings the '
        'button, with nothing tapped', (tester) async {
      final clock = MovableClock(at('17:59').toUtc());
      await openHome(tester, clock: clock);
      expect(byId('home-week'), findsOneWidget);
      expect(button(), findsNothing);
      clock.now = at('18:00').toUtc();
      // Home's turn timer was set for 18:00.
      await tester.pump(const Duration(minutes: 1));
      await settle(tester);
      expect(button(), findsOneWidget);
    });

    testWidgets('a day with an entry: no button', (tester) async {
      await openHome(
        tester,
        clock: Clock(fixed: at('19:00')),
        seed: (app) => app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: 500,
          currency: 'THB',
          localDate: '2026-10-02',
          category: SpendCategory.food,
        ),
      );
      expect(byId('home-week'), findsOneWidget);
      expect(button(), findsNothing);
    });

    testWidgets(
      'a spend added later the same day takes the mark away; the day stays '
      'noted, and the button stays away',
      (tester) async {
        final app = await openHome(tester, clock: Clock(fixed: at('19:00')));
        await tester.tapId('home-week-nothing');
        await settle(tester);
        expect(find.text('You noted 3 days this week'), findsOneWidget);

        await tester.tapId('home-add');
        await tester.enterId('add-amount', '50');
        await tester.tapId('add-cat-food');
        await tester.tapId('add-submit');
        await settle(tester);
        expect(await tester.runAsync(app.journal.nothingDays), isEmpty);
        expect(find.text('You noted 3 days this week'), findsOneWidget);
        expect(button(), findsNothing, reason: 'today has an entry');
        expect(line('Noted. Thanks for writing it down.'), findsOneWidget);
        // The next visit: the week's line, not the no-spend day's.
        app.services.lastAdd.value = null;
        await tester.pumpAndSettle();
        expect(line(noSpend), findsNothing);
      },
    );

    testWidgets('a save added later the same day keeps the mark', (tester) async {
      final app = await openHome(tester, clock: Clock(fixed: at('19:00')));
      await tester.tapId('home-week-nothing');
      await settle(tester);
      await tester.tapId('home-add');
      await tester.tapId('add-seg-saved');
      await tester.enterId('add-amount', '20');
      await tester.tapId('add-submit');
      await settle(tester);
      expect(await tester.runAsync(app.journal.nothingDays), {'2026-10-02'});
      expect(line('Into the rainbow it goes!'), findsOneWidget);
      // The next visit: the no-spend day's line again.
      app.services.lastAdd.value = null;
      await tester.pumpAndSettle();
      expect(line(noSpend), findsOneWidget);
    });
  });
}
