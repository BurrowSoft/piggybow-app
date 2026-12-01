import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/money/rate.dart';
import 'package:piggybow/summary/year_review.dart';

/// Feature 45's facts: from 1 December to 15 January, with ten entries in
/// the year; each card's fact, true and good, and left out when it's thin.
void main() {
  final t = DateTime.utc(2026, 1, 1);
  const w = Feeling.worthIt;
  var ids = 0;
  Entry entry(
    String date, {
    EntryType type = EntryType.spent,
    Feeling? feeling,
    SpendCategory category = SpendCategory.food,
    String? customCategory,
    int minor = 1000,
    String currency = 'THB',
    String? goalId,
    Rate? rate,
    int? converted,
    bool auto = false,
  }) {
    final spend = type == EntryType.spent;
    return Entry(
      id: 'e${++ids}',
      type: type,
      amountMinor: minor,
      currency: currency,
      localDate: date,
      createdAt: t,
      updatedAt: t,
      category: spend && customCategory == null ? category : null,
      customCategory: spend ? customCategory : null,
      feeling: spend ? feeling : null,
      goalId: spend ? null : goalId,
      repeatId: auto ? 'r1' : null,
      auto: auto,
      rate: rate,
      convertedMinor: converted,
    );
  }

  Goal goal(
    String name, {
    GoalStatus status = GoalStatus.active,
    DateTime? reachedAt,
    int target = 100000,
    int start = 0,
    DateTime? created,
  }) => Goal(
    id: name,
    name: name,
    targetMinor: target,
    startMinor: start,
    status: status,
    reachedAt: reachedAt,
    createdAt: created ?? t,
    updatedAt: t,
  );

  YearReview review(
    List<Entry> entries, {
    List<Goal> goals = const [],
    String? pigName,
  }) => yearReview(
    year: 2026,
    entries: entries,
    goals: goals,
    zone: 'Asia/Bangkok',
    pigName: pigName,
  );

  /// [n] spends in [month] ("2026-06"), one a day from the 1st.
  List<Entry> spends(int n, String month, {Feeling? feeling}) => [
    for (var d = 1; d <= n; d++)
      entry('$month-${'$d'.padLeft(2, '0')}', feeling: feeling),
  ];

  group('when it shows', () {
    test('from 1 December to 15 January: that year, then the year before', () {
      expect(reviewYearOn(DateTime(2026, 11, 30)), isNull);
      expect(reviewYearOn(DateTime(2026, 12, 1)), 2026);
      expect(reviewYearOn(DateTime(2026, 12, 31)), 2026);
      expect(reviewYearOn(DateTime(2027, 1, 1)), 2026);
      expect(reviewYearOn(DateTime(2027, 1, 15)), 2026);
      expect(reviewYearOn(DateTime(2027, 1, 16)), isNull);
      expect(reviewYearOn(DateTime(2026, 6, 15)), isNull);
    });

    test("ten entries in that year, a repeat's counted; another year's not", () {
      final december = DateTime(2026, 12, 1);
      int? year(List<Entry> entries, [DateTime? today]) =>
          reviewYearFor(today: today ?? december, entries: entries);
      expect(year(spends(9, '2026-06')), isNull);
      expect(year(spends(10, '2026-06')), 2026);
      expect(
        year([...spends(9, '2026-06'), entry('2026-07-01', auto: true)]),
        2026,
        reason: "a repeat's entry is money the person chose to track",
      );
      expect(
        year([
          ...spends(9, '2026-06'),
          ...spends(5, '2025-06'),
          ...spends(5, '2027-01'),
        ]),
        isNull,
        reason: 'only that year counts',
      );
      expect(year(spends(10, '2026-06'), DateTime(2027, 1, 15)), 2026);
      expect(
        year(spends(10, '2027-01'), DateTime(2027, 1, 15)),
        isNull,
        reason: "January's own entries are next year's",
      );
      expect(year(spends(20, '2026-06'), DateTime(2026, 11, 30)), isNull);
      expect(year(spends(20, '2026-06'), DateTime(2027, 1, 16)), isNull);
    });

    test('the review on a day: none outside its days or below ten', () {
      YearReview? on(DateTime today, List<Entry> entries) => yearReviewOn(
        today: today,
        entries: entries,
        goals: const [],
        zone: 'Asia/Bangkok',
      );
      expect(on(DateTime(2026, 12, 1), spends(9, '2026-06')), isNull);
      expect(on(DateTime(2026, 11, 30), spends(10, '2026-06')), isNull);
      expect(on(DateTime(2026, 12, 1), spends(10, '2026-06'))?.year, 2026);
      expect(on(DateTime(2027, 1, 2), spends(10, '2026-06'))?.year, 2026);
    });
  });

  group('a year', () {
    // Fun has the most "worth it" (4); March is the calmest month (4 of 5);
    // a save in dollars at its home amount; a take-out from the trip.
    final year = [
      // January: a spend with no feeling, and a repeat's rent.
      entry('2026-01-10', category: SpendCategory.groceries),
      entry('2026-01-27', category: SpendCategory.home, minor: 1200000, auto: true),
      // February: a save to no goal.
      entry('2026-02-01', type: EntryType.saved, minor: 50000),
      // March: five feelings, four worth it; two entries on the 5th.
      entry('2026-03-05', feeling: w, category: SpendCategory.fun),
      entry('2026-03-05'),
      entry('2026-03-12', feeling: w, category: SpendCategory.fun),
      entry('2026-03-19', feeling: w, category: SpendCategory.fun),
      entry('2026-03-26', feeling: w),
      entry('2026-03-28', feeling: Feeling.notSure),
      // June: five feelings, two worth it.
      entry('2026-06-02', feeling: w, category: SpendCategory.fun),
      entry('2026-06-09', feeling: w),
      entry('2026-06-16', feeling: Feeling.notReally, category: SpendCategory.transport),
      entry('2026-06-23', feeling: Feeling.notReally, category: SpendCategory.shopping),
      entry('2026-06-30', feeling: Feeling.notSure, category: SpendCategory.groceries),
      // August: $10.00 at 25 baht, ฿250.00 at home, to the trip; October:
      // ฿100.00 of it taken out.
      entry(
        '2026-08-01',
        type: EntryType.saved,
        minor: 1000,
        currency: 'USD',
        rate: const Rate(units: 25, scale: 0, direction: RateDirection.toHome),
        converted: 25000,
        goalId: 'Trip',
      ),
      entry('2026-10-01', type: EntryType.withdraw, minor: 10000, goalId: 'Trip'),
      // Other years never count.
      entry('2025-12-31', type: EntryType.saved, minor: 99900),
      entry('2027-01-01', feeling: w, category: SpendCategory.gifts),
      entry('2027-01-02', feeling: w, category: SpendCategory.gifts),
      entry('2027-01-03', feeling: w, category: SpendCategory.gifts),
    ];
    final goals = [
      goal('Trip'),
      goal('Bike', status: GoalStatus.reached, reachedAt: DateTime.utc(2026, 7, 20, 5)),
      // 01:00 on 1 January 2026 in Bangkok: 2026.
      goal('Early', status: GoalStatus.reached, reachedAt: DateTime.utc(2025, 12, 31, 18)),
      // 01:00 on 1 January 2027 in Bangkok: not 2026.
      goal('Late', status: GoalStatus.reached, reachedAt: DateTime.utc(2026, 12, 31, 18)),
      goal('Old', status: GoalStatus.reached, reachedAt: DateTime.utc(2025, 6, 1)),
    ];

    test("each card's fact", () {
      final r = review(year, goals: goals, pigName: 'Mochi');
      expect(r.year, 2026);
      expect(r.pigName, 'Mochi');
      expect(r.entries, 16, reason: "every type, a repeat's too");
      expect(r.days, 15);
      expect(r.savedMinor, 50000 + 25000 - 10000, reason: 'saves less take-outs, at home');
      expect(r.worthCategoryId, SpendCategory.fun.id);
      expect(r.worthCount, 4);
      expect(r.goalsReached, ['Early', 'Bike'], reason: "by the phone's date, in order");
      expect(r.goalProgress, isNull, reason: 'a goal was reached');
      expect(r.calmMonth, DateTime(2026, 3));
      expect(r.cards, [
        ReviewCard.intro,
        ReviewCard.noted,
        ReviewCard.saved,
        ReviewCard.worth,
        ReviewCard.goalsReached,
        ReviewCard.calm,
        ReviewCard.thanks,
      ]);
    });

    test('with no goal reached in the year: the trip, 15% of the way', () {
      final r = review(year, goals: [goal('Trip'), goals[4]]);
      expect(r.goalsReached, isEmpty);
      expect(r.goalProgress, const ReviewGoal('Trip', 15));
      expect(r.cards, contains(ReviewCard.goalProgress));
      expect(r.cards, isNot(contains(ReviewCard.goalsReached)));
    });

    test('no name: none', () {
      expect(review(year).pigName, isNull);
    });
  });

  group('each card left out when its facts are thin', () {
    test('the first, the things noted and the thanks are always there', () {
      final r = review(spends(10, '2026-06'));
      expect(r.cards, [ReviewCard.intro, ReviewCard.noted, ReviewCard.thanks]);
      expect(r.entries, 10);
      expect(r.days, 10);
    });

    test('what was put aside: saves less take-outs, never below 0', () {
      int saved(List<Entry> more) => review([...spends(10, '2026-06'), ...more]).savedMinor;
      expect(saved([entry('2026-07-01', type: EntryType.saved, minor: 30000)]), 30000);
      expect(
        saved([
          entry('2026-07-01', type: EntryType.saved, minor: 30000),
          entry('2026-07-02', type: EntryType.withdraw, minor: 50000, goalId: 'g'),
        ]),
        0,
      );
      expect(
        saved([entry('2026-07-01', type: EntryType.saved, minor: 20000, auto: true)]),
        20000,
        reason: "a repeat's save counts",
      );
      final none = review([
        ...spends(10, '2026-06'),
        entry('2026-07-01', type: EntryType.saved, minor: 30000),
        entry('2026-07-02', type: EntryType.withdraw, minor: 30000, goalId: 'g'),
      ]);
      expect(none.savedMinor, 0);
      expect(none.cards, isNot(contains(ReviewCard.saved)));
    });

    test('the most worth-it category: three at least, and strictly ahead', () {
      YearReview worth(List<Entry> felt) => review([...spends(10, '2026-06'), ...felt]);
      Entry fun(String date) => entry(date, feeling: w, category: SpendCategory.fun);
      Entry food(String date) => entry(date, feeling: w);
      final two = worth([fun('2026-07-01'), fun('2026-07-02')]);
      expect(two.worthCategoryId, isNull);
      expect(two.cards, isNot(contains(ReviewCard.worth)));
      final three = worth([fun('2026-07-01'), fun('2026-07-02'), fun('2026-07-03'), food('2026-07-04')]);
      expect(three.worthCategoryId, SpendCategory.fun.id);
      expect(three.worthCount, 3);
      expect(three.cards, contains(ReviewCard.worth));
      expect(
        worth([
          fun('2026-07-01'),
          fun('2026-07-02'),
          fun('2026-07-03'),
          food('2026-07-04'),
          food('2026-07-05'),
          food('2026-07-06'),
        ]).worthCategoryId,
        isNull,
        reason: 'a tie: neither is the most',
      );
      expect(
        worth([
          for (final d in ['01', '02', '03'])
            entry('2026-07-$d', feeling: Feeling.notReally, category: SpendCategory.fun),
        ]).worthCategoryId,
        isNull,
        reason: 'only "worth it" counts',
      );
      expect(
        worth([
          for (final d in ['01', '02', '03'])
            entry('2026-07-$d', feeling: w, customCategory: '${CustomCategory.idPrefix}tea'),
        ]).worthCategoryId,
        '${CustomCategory.idPrefix}tea',
        reason: 'a category of your own counts by its id',
      );
    });

    test('a goal on its way: from 10%, the furthest along, active only', () {
      ReviewGoal? progress(List<Goal> goals, [List<Entry> more = const []]) =>
          review([...spends(10, '2026-06'), ...more], goals: goals).goalProgress;
      expect(progress([goal('Bike', start: 9999)]), isNull, reason: '9%');
      expect(progress([goal('Bike', start: 10000)]), const ReviewGoal('Bike', 10));
      expect(
        progress([goal('Bike', start: 40000), goal('Trip', start: 60000)]),
        const ReviewGoal('Trip', 60),
      );
      expect(
        progress([
          goal('Bike', start: 40000, created: DateTime.utc(2026, 2)),
          goal('Trip', start: 40000, created: DateTime.utc(2026, 1)),
        ]),
        const ReviewGoal('Trip', 40),
        reason: 'the older of two equals',
      );
      expect(
        progress([goal('Bike', status: GoalStatus.ended, start: 90000)]),
        isNull,
        reason: 'an ended goal is no longer on its way',
      );
      // Its progress is everything that names it, any year: what was already
      // saved, plus its saves, less what was taken out.
      expect(
        progress(
          [goal('Bike', start: 5000)],
          [
            entry('2025-11-01', type: EntryType.saved, minor: 30000, goalId: 'Bike'),
            entry('2026-07-01', type: EntryType.saved, minor: 10000, goalId: 'Bike'),
            entry('2026-07-02', type: EntryType.withdraw, minor: 20000, goalId: 'Bike'),
          ],
        ),
        const ReviewGoal('Bike', 25),
      );
      // A goal reached the year before isn't this year's: the one on its way
      // shows instead.
      final r = review(
        spends(10, '2026-06'),
        goals: [
          goal('Old', status: GoalStatus.reached, reachedAt: DateTime.utc(2025, 3, 1)),
          goal('Trip', start: 50000),
        ],
      );
      expect(r.goalsReached, isEmpty);
      expect(r.goalProgress, const ReviewGoal('Trip', 50));
      expect(r.cards, contains(ReviewCard.goalProgress));
    });

    test('the goals reached, from four on: every name, in order', () {
      final r = review(
        spends(10, '2026-06'),
        goals: [
          for (final (name, month) in [('D', 4), ('B', 2), ('A', 1), ('C', 3)])
            goal(name, status: GoalStatus.reached, reachedAt: DateTime.utc(2026, month, 10)),
          goal('Trip', start: 90000),
        ],
      );
      expect(r.goalsReached, ['A', 'B', 'C', 'D']);
      expect(r.goalProgress, isNull);
      expect(r.cards, contains(ReviewCard.goalsReached));
    });

    test('the calmest month: five feelings at least, the highest share, a '
        'tie to the later month, and some "worth it" in it', () {
      DateTime? calm(List<Entry> felt) => review([...spends(10, '2026-06'), ...felt]).calmMonth;
      List<Entry> month(String m, {required int worth, required int other}) => [
        for (var d = 1; d <= worth; d++) entry('2026-$m-${'$d'.padLeft(2, '0')}', feeling: w),
        for (var d = 1; d <= other; d++)
          entry('2026-$m-${'${d + 15}'.padLeft(2, '0')}', feeling: Feeling.notSure),
      ];
      expect(calm(month('02', worth: 4, other: 0)), isNull, reason: 'four feelings');
      expect(calm(month('02', worth: 0, other: 6)), isNull, reason: 'none felt worth it');
      expect(calm(month('02', worth: 5, other: 0)), DateTime(2026, 2));
      expect(
        calm([...month('02', worth: 3, other: 2), ...month('04', worth: 3, other: 2)]),
        DateTime(2026, 4),
        reason: 'a tie goes to the later month',
      );
      // Two thirds each (4 of 6, 6 of 9): a tie, exactly; 5 of 7 leads both.
      expect(
        calm([...month('05', worth: 4, other: 2), ...month('07', worth: 6, other: 3)]),
        DateTime(2026, 7),
      );
      expect(
        calm([
          ...month('05', worth: 4, other: 2),
          ...month('07', worth: 6, other: 3),
          ...month('03', worth: 5, other: 2),
        ]),
        DateTime(2026, 3),
      );
      // A share, not a count: March's 5 of 5 beats July's 20 of 25.
      expect(
        calm([
          ...month('03', worth: 5, other: 0),
          ...month('07', worth: 20, other: 5),
        ]),
        DateTime(2026, 3),
      );
      expect(
        review([...spends(10, '2026-06'), ...month('02', worth: 3, other: 2)]).cards,
        contains(ReviewCard.calm),
      );
    });
  });
}
