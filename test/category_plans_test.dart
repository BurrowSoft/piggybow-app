import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/money/money.dart' show maxAmountMinor;
import 'package:piggybow/money/rate.dart';
import 'package:piggybow/repeat/repeat.dart' show RepeatSchedule;
import 'package:piggybow/summary/category_plans.dart';
import 'package:piggybow/summary/summary.dart';

import 'helpers.dart' show MovableClock;

/// Category plans (feature 37): an optional monthly amount per spending
/// category, kept as one setting. Summary's current month shows each one as
/// "spent of plan", or "Plan reached" at or past it: never an amount past
/// the plan, never a score. (Tests run on Friday 2 October 2026.)
void main() {
  late JournalStore store;
  var ids = 0;

  setUp(() async {
    ids = 0;
    store = await JournalStore.inMemory(
      clock: MovableClock(DateTime.utc(2026, 10, 2, 2)),
      newId: () => 'e${++ids}',
    );
  });

  tearDown(() => store.close());

  group('the store', () {
    test('none to start; set, changed and taken away, each by category',
        () async {
      expect(await store.categoryPlans(), isEmpty);
      await store.setCategoryPlan('food', 300000);
      await store.setCategoryPlan('c:bubble', 50000);
      expect(await store.categoryPlans(), {'food': 300000, 'c:bubble': 50000});
      await store.setCategoryPlan('food', 250000);
      expect((await store.categoryPlans())['food'], 250000);
      await store.removeCategoryPlan('food');
      expect(await store.categoryPlans(), {'c:bubble': 50000});
      await store.removeCategoryPlan('food');
      expect(await store.categoryPlans(), {'c:bubble': 50000},
          reason: 'taking away one that is gone changes nothing');
      await store.removeCategoryPlan('c:bubble');
      expect(await store.categoryPlans(), isEmpty);
      expect(await store.isBlank(), isTrue, reason: 'no plan left behind');
    });

    test('refuses an amount of 0, below 0 or over the cap, and a category '
        'this build lacks', () async {
      for (final minor in [0, -1, maxAmountMinor + 1]) {
        await expectLater(
          store.setCategoryPlan('food', minor),
          throwsArgumentError,
          reason: '$minor',
        );
      }
      for (final id in ['pets', '', 'c:', 'C:bubble']) {
        await expectLater(
          store.setCategoryPlan(id, 1000),
          throwsArgumentError,
          reason: id,
        );
      }
      await store.setCategoryPlan('food', maxAmountMinor);
      expect((await store.categoryPlans())['food'], maxAmountMinor);
    });

    test('a plan makes the journal not blank, travels in a backup, and '
        'Delete everything erases it', () async {
      await store.setCategoryPlan('transport', 120000);
      expect(await store.isBlank(), isFalse);
      expect(JournalStore.travels, contains('category_plans'));
      final snap = await store.snapshot();
      expect(snap.settings['category_plans'], {'transport': 120000});
      await store.wipe();
      expect(await store.categoryPlans(), isEmpty);
    });
  });

  group("the month's rows", () {
    final october = periodContaining(PeriodKind.month, '2026-10-02');
    const today = '2026-10-02';
    const order = ['food', 'groceries', 'transport', 'c:bubble'];

    SummaryEntry spent(String category, int minor, [String day = today]) =>
        SummaryEntry(
          type: 'spent',
          amountMinor: minor,
          category: category,
          localDate: day,
        );

    test("the month's spends in the category, by their home amount; saves, "
        'take-outs, other categories and other months never count', () {
      final rows = categoryPlanRows(
        period: october,
        today: today,
        plans: const {'food': 300000},
        order: order,
        entries: [
          spent('food', 100000),
          spent('food', 20000, '2026-10-01'),
          spent('food', 99999, '2026-09-30'),
          spent('groceries', 50000),
          const SummaryEntry(type: 'saved', amountMinor: 70000, localDate: today),
          const SummaryEntry(
            type: 'withdraw',
            amountMinor: 30000,
            localDate: today,
          ),
        ],
      );
      expect(rows, hasLength(1));
      expect(rows.single.categoryId, 'food');
      expect(rows.single.spentMinor, 120000);
      expect(rows.single.planMinor, 300000);
      expect(rows.single.reached, isFalse);
      expect(rows.single.percent, 40);
    });

    test('a spend in another currency counts by its home amount, and a '
        "repeat's entry counts on its own day", () async {
      await store.setCurrency('THB');
      await store.addEntry(
        type: EntryType.spent,
        amountMinor: 1234,
        currency: 'EUR',
        localDate: '2026-10-01',
        category: SpendCategory.food,
        rate: const Rate(units: 3912, scale: 2, direction: RateDirection.toHome),
      );
      await store.addEntry(
        type: EntryType.spent,
        amountMinor: 50000,
        currency: 'THB',
        localDate: '2026-09-02',
        category: SpendCategory.food,
        repeat: const RepeatSchedule.monthly(2),
        today: '2026-09-02',
      );
      final added = await store.catchUpRepeats(today: today);
      expect(added.single.auto, isTrue);
      final entries = await store.entries();
      final euros = entries.firstWhere((e) => e.currency == 'EUR');
      final rows = categoryPlanRows(
        period: october,
        today: today,
        plans: const {'food': 300000},
        order: order,
        entries: [for (final e in entries) SummaryEntry.of(e)],
      );
      expect(rows.single.spentMinor, euros.homeMinor + 50000);
      expect(euros.homeMinor, isNot(1234));
    });

    test('reached at exactly the plan and past it, never more than a full '
        'bar; the bar is the floored share', () {
      CategoryPlanRow row(int spentMinor) => categoryPlanRows(
        period: october,
        today: today,
        plans: const {'food': 300000},
        order: order,
        entries: [spent('food', spentMinor)],
      ).single;
      expect(row(299999).reached, isFalse);
      expect(row(299999).percent, 99);
      expect(row(300000).reached, isTrue);
      expect(row(300000).percent, 100);
      expect(row(420000).reached, isTrue);
      expect(row(420000).percent, 100, reason: 'a full bar, nothing past it');
      expect(row(150000).percent, 50);
    });

    test('a plan with nothing spent yet is a row at 0; rows follow the '
        "categories' order; a hidden category's plan isn't shown", () {
      final rows = categoryPlanRows(
        period: october,
        today: today,
        plans: const {
          'c:bubble': 50000,
          'transport': 120000,
          'food': 300000,
          'fun': 80000,
        },
        // Fun is hidden: not among the categories shown.
        order: order,
        entries: [spent('transport', 130000)],
      );
      expect([for (final r in rows) r.categoryId], [
        'food',
        'transport',
        'c:bubble',
      ]);
      expect(rows.first.spentMinor, 0);
      expect(rows.first.reached, isFalse);
      expect(rows.first.percent, 0);
      expect(rows[1].reached, isTrue);
    });

    test('only the current month: none on a past month or in a week', () {
      const plans = {'food': 300000};
      final entries = [spent('food', 1000, '2026-09-10')];
      expect(
        categoryPlanRows(
          period: periodContaining(PeriodKind.month, '2026-09-10'),
          today: today,
          plans: plans,
          order: order,
          entries: entries,
        ),
        isEmpty,
        reason: 'a plan has no history',
      );
      expect(
        categoryPlanRows(
          period: periodContaining(PeriodKind.week, today),
          today: today,
          plans: plans,
          order: order,
          entries: entries,
        ),
        isEmpty,
        reason: 'plans are monthly',
      );
      expect(
        categoryPlanRows(
          period: october,
          today: today,
          plans: const {},
          order: order,
          entries: entries,
        ),
        isEmpty,
      );
    });
  });
}
