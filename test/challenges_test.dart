import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/challenges/challenges.dart';
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/repeat/repeat.dart' show RepeatSchedule;

/// Gentle challenges (feature 41): every step is something the person did
/// in the app, and nothing counts what they didn't do. Worked out from the
/// journal; one at a time; stopping leaves no trace; finishing is recorded
/// once. (2026-10-02 is a Friday; 10-03 and 10-04 its weekend.)
void main() {
  late MovableClock clock;
  late JournalStore store;
  var ids = 0;

  setUp(() async {
    ids = 0;
    clock = MovableClock(DateTime.utc(2026, 10, 2, 2));
    store = await JournalStore.inMemory(clock: clock, newId: () => 'e${++ids}');
  });

  tearDown(() => store.close());

  /// [kind]'s steps, started on [startedOn], as the journal holds now.
  Future<int> steps(ChallengeKind kind, String startedOn) async {
    await store.startChallenge(kind, today: startedOn);
    final progress = await store.challengeProgress();
    await store.stopChallenge();
    return progress!.steps;
  }

  Future<Entry> spend(String day) => store.addEntry(
    type: EntryType.spent,
    amountMinor: 1000,
    currency: 'THB',
    localDate: day,
    category: SpendCategory.food,
  );

  Future<Entry> save(String day) => store.addEntry(
    type: EntryType.saved,
    amountMinor: 1000,
    currency: 'THB',
    localDate: day,
  );

  group('No-spend weekend: a Saturday and its Sunday marked "Nothing today"', () {
    test('an empty weekend counts nothing; each day marked counts', () async {
      expect(await steps(ChallengeKind.noSpendWeekend, '2026-10-02'), 0);
      await store.markNothingDay('2026-10-03');
      expect(await steps(ChallengeKind.noSpendWeekend, '2026-10-02'), 1);
      await store.markNothingDay('2026-10-04');
      expect(await steps(ChallengeKind.noSpendWeekend, '2026-10-02'), 2);
    });

    test("a weekday doesn't count, nor a day with a spend, nor a day before "
        'the start', () async {
      await store.markNothingDay('2026-10-05'); // A Monday.
      await store.markNothingDay('2026-09-26'); // Before the start.
      await store.markNothingDay('2026-09-27');
      await store.markNothingDay('2026-10-10');
      await spend('2026-10-11');
      await store.markNothingDay('2026-10-11'); // A spend that day.
      expect(await steps(ChallengeKind.noSpendWeekend, '2026-10-02'), 1);
    });

    test('the best weekend counts: progress never goes back', () async {
      await store.markNothingDay('2026-10-03');
      await store.markNothingDay('2026-10-04');
      await store.markNothingDay('2026-10-10');
      await spend('2026-10-11');
      expect(await steps(ChallengeKind.noSpendWeekend, '2026-10-02'), 2);
    });
  });

  group('Save something every week for 4 weeks', () {
    test('weeks with a save, in a row or not, a repeat\'s too; a week counts '
        'once; a save before the start, never', () async {
      await save('2026-09-30'); // Before the start.
      await save('2026-10-02');
      await save('2026-10-03'); // The same week.
      expect(await steps(ChallengeKind.saveWeekly, '2026-10-01'), 1);
      // Every Monday from 5 October, the first by hand.
      await store.addEntry(
        type: EntryType.saved,
        amountMinor: 1000,
        currency: 'THB',
        localDate: '2026-10-05',
        repeat: const RepeatSchedule.weekly(DateTime.monday),
        today: '2026-10-05',
      );
      expect(await steps(ChallengeKind.saveWeekly, '2026-10-01'), 2);
      // A gap: nothing the week of 12 October by hand; the repeat's own
      // saves then count, as the person set them up.
      final added = await store.catchUpRepeats(today: '2026-10-19');
      expect([for (final e in added) (e.localDate, e.auto)], [
        ('2026-10-12', true),
        ('2026-10-19', true),
      ]);
      expect(await steps(ChallengeKind.saveWeekly, '2026-10-01'), 4);
    });
  });

  group('Note 7 days', () {
    test('days with an entry noted or "Nothing today", in a row or not; a '
        "repeat's own entry doesn't count; nor a day before the start", () async {
      // Every Thursday from 24 September, the first by hand (before the
      // start); its catch-up adds 1 and 8 October on its own.
      await store.addEntry(
        type: EntryType.spent,
        amountMinor: 1000,
        currency: 'THB',
        localDate: '2026-09-24',
        category: SpendCategory.home,
        repeat: const RepeatSchedule.weekly(DateTime.thursday),
        today: '2026-09-24',
      );
      await store.catchUpRepeats(today: '2026-10-08');
      await spend('2026-10-01');
      await spend('2026-10-01'); // The same day.
      await spend('2026-10-03');
      await store.markNothingDay('2026-10-05');
      expect(await steps(ChallengeKind.noteSevenDays, '2026-10-01'), 3);
    });

    test('seven days finish it, and no more count', () async {
      for (var d = 1; d <= 9; d++) {
        await spend('2026-10-${d.toString().padLeft(2, '0')}');
      }
      expect(await steps(ChallengeKind.noteSevenDays, '2026-10-01'), 7);
    });
  });

  group('Wait a day before 3 wants', () {
    test('wants added since the start and answered on or after their day '
        'count, whatever the answer', () async {
      Future<String> want(String name, {String on = '2026-10-02'}) async =>
          (await store.addWant(
            name: name,
            currency: 'THB',
            waitDays: 1,
            today: on,
          )).id;
      // Let go on its day: counts.
      final boots = await want('Boots');
      await store.letWantGo(boots, today: '2026-10-03');
      // Bought a day after its day: counts.
      final lamp = await want('Lamp');
      final bought = await spend('2026-10-04');
      await store.wantAdded(lamp, entryId: bought.id, today: '2026-10-04');
      // Answered early, from the list: it didn't wait.
      final mug = await want('Mug');
      await store.letWantGo(mug, today: '2026-10-02');
      // "Ask me tomorrow": not answered yet.
      final hat = await want('Hat');
      await store.askWantTomorrow(hat, today: '2026-10-03');
      // Removed: gone, nothing to count.
      final kite = await want('Kite');
      await store.removeWant(kite);
      // Before the start.
      final old = await want('Old', on: '2026-10-01');
      await store.letWantGo(old, today: '2026-10-02');
      expect(await steps(ChallengeKind.waitWants, '2026-10-02'), 2);
    });
  });

  group('the store', () {
    test('one at a time; stopping is silent and leaves no trace', () async {
      expect(await store.activeChallenge(), isNull);
      await store.startChallenge(ChallengeKind.saveWeekly, today: '2026-10-02');
      expect(
        await store.activeChallenge(),
        const ActiveChallenge(ChallengeKind.saveWeekly, '2026-10-02'),
      );
      await expectLater(
        store.startChallenge(ChallengeKind.waitWants, today: '2026-10-02'),
        throwsStateError,
      );
      await store.stopChallenge();
      expect(await store.activeChallenge(), isNull);
      expect(await store.challengesDone(), isEmpty, reason: 'no trace');
      // Another can start now.
      await store.startChallenge(ChallengeKind.waitWants, today: '2026-10-02');
      expect((await store.activeChallenge())!.kind, ChallengeKind.waitWants);
    });

    test('finished: listed as done on its day, no longer on, once', () async {
      await store.startChallenge(
        ChallengeKind.noSpendWeekend,
        today: '2026-10-02',
      );
      await store.markNothingDay('2026-10-03');
      expect(await store.finishChallenge(today: '2026-10-03'), isNull,
          reason: '1 of 2 days');
      expect((await store.challengeProgress())!.steps, 1);
      await store.markNothingDay('2026-10-04');
      expect(
        await store.finishChallenge(today: '2026-10-04'),
        ChallengeKind.noSpendWeekend,
      );
      expect(await store.activeChallenge(), isNull);
      expect(await store.challengesDone(), [
        const DoneChallenge(ChallengeKind.noSpendWeekend, '2026-10-04'),
      ]);
      expect(await store.finishChallenge(today: '2026-10-04'), isNull,
          reason: 'once');
      // Done ones can start again, and stay listed.
      await store.startChallenge(
        ChallengeKind.noSpendWeekend,
        today: '2026-10-05',
      );
      expect(await store.challengesDone(), hasLength(1));
    });

    test('Delete everything clears both', () async {
      await store.startChallenge(ChallengeKind.saveWeekly, today: '2026-10-02');
      await store.wipe();
      expect(await store.activeChallenge(), isNull);
      expect(await store.challengesDone(), isEmpty);
    });

    test('a record this build never writes reads as none', () {
      for (final bad in [
        null,
        'x',
        {'id': 'nope', 'started_on': '2026-10-02'},
        {'id': 'save_weekly', 'started_on': '2026-02-30'},
        {'id': 'save_weekly'},
      ]) {
        expect(ActiveChallenge.fromMap(bad), isNull, reason: '$bad');
      }
      expect(
        DoneChallenge.fromMap({'id': 'wait_wants', 'done_on': 'soon'}),
        isNull,
      );
      expect(
        ActiveChallenge.fromMap({'id': 'wait_wants', 'started_on': '2026-10-02'}),
        const ActiveChallenge(ChallengeKind.waitWants, '2026-10-02'),
      );
    });
  });
}

class MovableClock extends Clock {
  MovableClock(this.now);

  DateTime now;

  @override
  DateTime nowUtc() => now;
}
