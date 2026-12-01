import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/fixtures/launch_fixture.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/summary/year_review.dart';

/// The year in review's launch fixtures, for the flows on a phone: each one's
/// day, and the review it gives, worked out here from the journal it writes,
/// so each card's number is checked rather than only seen.
void main() {
  Future<(LaunchFixture, JournalStore)> written(String id, String today) async {
    final f = LaunchFixture.byId(id, '{"cases": []}');
    expect(f.error, isNull, reason: id);
    expect(f.check(today), isNull, reason: id);
    var ids = 0;
    final store = await JournalStore.inMemory(
      clock: f.clock,
      newId: () => 'id${++ids}',
    );
    addTearDown(store.close);
    expect(await f.write(store), isNull, reason: id);
    return (f, store);
  }

  Future<YearReview?> review(
    JournalStore store,
    DateTime today, {
    String? pigName,
  }) async => yearReviewOn(
    today: today,
    entries: await store.entries(),
    goals: await store.goals(),
    zone: 'Asia/Bangkok',
    pigName: pigName,
  );

  test('the route takes ids with an underscore', () {
    expect(fixtureIdOf('/fixture/YEAR_FULL'), 'YEAR_FULL');
    expect(fixtureIdOf('/fixture/YEAR_FULL/x'), isNull);
  });

  test('YEAR_FULL: every card, each number as planned', () async {
    final (f, store) = await written('YEAR_FULL', '2026-12-01');
    expect(f.pigName, 'Pip');
    expect(await store.currency(), 'USD');
    final entries = await store.entries();
    expect(entries, hasLength(40));
    expect({for (final e in entries) e.localDate}.length, greaterThanOrEqualTo(25));
    expect({for (final e in entries) e.localDate.substring(0, 7)}, hasLength(8));
    final spentIn = {
      for (final e in entries)
        if (e.type == EntryType.spent) e.category,
    };
    expect(spentIn, hasLength(4));

    final r = (await review(store, DateTime(2026, 12, 1), pigName: 'Pip'))!;
    expect(r.year, 2026);
    expect(r.pigName, 'Pip');
    expect(r.entries, 40);
    expect(r.savedMinor, 50000, reason: r'12 × $50.00 less $100.00');
    expect(r.worthCategoryId, 'food');
    expect(r.worthCount, 6);
    expect(r.goalsReached, ['Bike']);
    expect(r.calmMonth?.month, DateTime.october);
    expect(r.cards, [
      ReviewCard.intro,
      ReviewCard.noted,
      ReviewCard.saved,
      ReviewCard.worth,
      ReviewCard.goalsReached,
      ReviewCard.calm,
      ReviewCard.thanks,
    ]);
    final bike = (await store.goals()).single;
    expect(bike.name, 'Bike');
    expect(bike.targetMinor, 30000);
    expect(bike.reachedAt, isNotNull);
    expect(bike.reachedAt!.toUtc(), DateTime.utc(2026, 8, 14, 5));
  });

  test('YEAR_NOGOAL: no goal reached; "Trip" on its way at 15%', () async {
    final (_, store) = await written('YEAR_NOGOAL', '2026-12-01');
    final r = (await review(store, DateTime(2026, 12, 1)))!;
    expect(r.entries, 40);
    expect(r.savedMinor, 50000);
    expect(r.goalsReached, isEmpty);
    expect(r.goalProgress, const ReviewGoal('Trip', 15));
    expect(r.cards, contains(ReviewCard.goalProgress));
    expect(r.cards, isNot(contains(ReviewCard.goalsReached)));
  });

  test('YEAR_NINE: one short of the floor, no review', () async {
    final (_, store) = await written('YEAR_NINE', '2026-12-01');
    expect(await store.entries(), hasLength(9));
    expect(await review(store, DateTime(2026, 12, 1)), isNull);
  });

  test('YEAR_TIE: Food and Transport at 4 each, no worth-it card', () async {
    final (_, store) = await written('YEAR_TIE', '2026-12-01');
    final r = (await review(store, DateTime(2026, 12, 1)))!;
    expect(r.worthCategoryId, isNull);
    expect(r.cards, isNot(contains(ReviewCard.worth)));
    expect(r.calmMonth?.month, DateTime.october);
  });

  test('YEAR_JAN: 2025 reviewed on 10 January, nothing on the 16th', () async {
    final (_, store) = await written('YEAR_JAN', '2026-01-10');
    final entries = await store.entries();
    expect([for (final e in entries) if (e.localDate.startsWith('2025')) e], hasLength(12));
    expect([for (final e in entries) if (e.localDate.startsWith('2026')) e], hasLength(3));
    final r = (await review(store, DateTime(2026, 1, 10)))!;
    expect(r.year, 2025);
    expect(r.entries, 12);
    final (later, laterStore) = await written('YEAR_JAN16', '2026-01-16');
    expect(later.now, DateTime.utc(2026, 1, 16, 5));
    expect(await review(laterStore, DateTime(2026, 1, 16)), isNull);
  });

  test('each fixture runs only on its day', () {
    for (final (id, today) in [
      ('YEAR_FULL', '2026-12-01'),
      ('YEAR_NOGOAL', '2026-12-01'),
      ('YEAR_NINE', '2026-12-01'),
      ('YEAR_TIE', '2026-12-01'),
      ('YEAR_JAN', '2026-01-10'),
      ('YEAR_JAN16', '2026-01-16'),
    ]) {
      final f = LaunchFixture.byId(id, '{"cases": []}');
      expect(f.check(today), isNull, reason: id);
      expect(f.check('2026-12-02'), isNotNull, reason: id);
    }
  });
}
