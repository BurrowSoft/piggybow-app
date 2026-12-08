import 'dart:math' show Random;

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart' show initializeDateFormatting;
import 'package:piggybow/summary/summary.dart';

/// The plan's category labels (§2), standing in for the ARB lookup.
const labels = {
  'food': 'Food & drinks',
  'groceries': 'Groceries',
  'transport': 'Transport',
  'home': 'Home & bills',
  'shopping': 'Shopping',
  'fun': 'Fun & going out',
  'health': 'Health & care',
  'gifts': 'Gifts & giving',
  'other': 'Other',
};
String label(String id) => labels[id]!;

/// PB Mobile Tester's fixture S1 (testing/pr4-flows-layout-golden-list.md): today Wednesday
/// 2 December 2026, USD, plan 150.00.
const s1Today = '2026-12-02';
const s1Plan = 15000;
const s1 = [
  SummaryEntry(type: 'spent', amountMinor: 10000, category: 'home', localDate: '2026-11-30'),
  SummaryEntry(type: 'spent', amountMinor: 1250, category: 'food', feeling: 'worth_it', localDate: '2026-12-01'),
  SummaryEntry(type: 'spent', amountMinor: 320, category: 'transport', feeling: 'not_sure', localDate: '2026-12-02'),
  SummaryEntry(type: 'saved', amountMinor: 5000, localDate: '2026-12-01'),
  SummaryEntry(type: 'spent', amountMinor: 4500, category: 'fun', feeling: 'not_really', localDate: '2026-11-24'),
  SummaryEntry(type: 'saved', amountMinor: 2000, localDate: '2026-11-25'),
];

Summary s1Summary(PeriodKind kind, String anyDay) => summarize(
  period: periodContaining(kind, anyDay),
  today: s1Today,
  entries: s1,
  planMinor: s1Plan,
  locale: 'en_US',
  categoryLabel: label,
);

void main() {
  setUpAll(() => initializeDateFormatting());

  group('fixture S1', () {
    test('the current week, Nov 30 – Dec 6', () {
      final s = s1Summary(PeriodKind.week, s1Today);
      expect(s.label, 'Nov 30 – Dec 6');
      expect(s.spentMinor, 11570);
      expect(s.savedMinor, 5000);
      expect(s.categories, const [
        CategoryRow('home', 10000, 86),
        CategoryRow('food', 1250, 11),
        CategoryRow('transport', 320, 3),
      ]);
      expect(s.categories.fold<int>(0, (t, r) => t + r.percent), 100);
      expect([s.worth, s.notSure, s.notReally], [1, 1, 0]);
      expect(s.showWorth, isTrue);
      expect(s.planPercent, 77);
      expect(s.hasPrev, isTrue);
      expect(s.hasNext, isFalse, reason: 'the current period');
      expect(s.isEmpty, isFalse);
    });

    test('the oldest week, Nov 23 – Nov 29: no plan bar, previous disabled', () {
      final s = s1Summary(PeriodKind.week, '2026-11-26');
      expect(s.label, 'Nov 23 – Nov 29');
      expect(s.spentMinor, 4500);
      expect(s.savedMinor, 2000);
      expect(s.categories, const [CategoryRow('fun', 4500, 100)]);
      expect([s.worth, s.notSure, s.notReally], [0, 0, 1]);
      expect(s.planPercent, isNull, reason: 'the plan bar is for the current week only');
      expect(s.hasPrev, isFalse, reason: "the oldest entry's period");
      expect(s.hasNext, isTrue);
    });

    test('December 2026: the Monday spend is November\'s, never December\'s', () {
      final s = s1Summary(PeriodKind.month, s1Today);
      expect(s.label, 'December 2026');
      expect(s.spentMinor, 1570);
      expect(s.savedMinor, 5000);
      expect(s.categories, const [CategoryRow('food', 1250, 80), CategoryRow('transport', 320, 20)]);
      expect([s.worth, s.notSure, s.notReally], [1, 1, 0]);
      expect(s.planPercent, isNull, reason: 'week view only');
      expect(s.hasPrev, isTrue);
      expect(s.hasNext, isFalse);
    });

    test('November 2026', () {
      final s = s1Summary(PeriodKind.month, '2026-11-01');
      expect(s.label, 'November 2026');
      expect(s.spentMinor, 14500);
      expect(s.savedMinor, 2000);
      expect(s.categories, const [CategoryRow('home', 10000, 69), CategoryRow('fun', 4500, 31)]);
      expect([s.worth, s.notSure, s.notReally], [0, 0, 1]);
      expect(s.hasPrev, isFalse);
      expect(s.hasNext, isTrue);
    });
  });

  group('periods', () {
    test('weeks start on Monday whatever the day given', () {
      for (final day in ['2026-11-30', '2026-12-02', '2026-12-06']) {
        expect(periodContaining(PeriodKind.week, day), const Period(PeriodKind.week, '2026-11-30', '2026-12-06'));
      }
    });

    test('months, including February in a leap year', () {
      expect(periodContaining(PeriodKind.month, '2028-02-15'), const Period(PeriodKind.month, '2028-02-01', '2028-02-29'));
      expect(periodContaining(PeriodKind.month, '2027-02-15'), const Period(PeriodKind.month, '2027-02-01', '2027-02-28'));
      expect(periodContaining(PeriodKind.month, '2026-12-31'), const Period(PeriodKind.month, '2026-12-01', '2026-12-31'));
    });

    test('shifting crosses years both ways', () {
      final jan = periodContaining(PeriodKind.month, '2027-01-10');
      expect(periodShift(jan, -1), const Period(PeriodKind.month, '2026-12-01', '2026-12-31'));
      expect(periodShift(periodShift(jan, -1), 1), jan);
      final week = periodContaining(PeriodKind.week, '2026-12-30');
      expect(week, const Period(PeriodKind.week, '2026-12-28', '2027-01-03'));
      expect(periodShift(week, 1), const Period(PeriodKind.week, '2027-01-04', '2027-01-10'));
      expect(periodShift(week, -1), const Period(PeriodKind.week, '2026-12-21', '2026-12-27'));
    });

    test('a malformed date throws', () {
      expect(() => periodContaining(PeriodKind.week, '2026-2-1'), throwsArgumentError);
      expect(() => periodContaining(PeriodKind.month, '2026-02-30'), throwsArgumentError);
    });
  });

  group('labels', () {
    String week(String day, {String today = s1Today, String locale = 'en_US'}) =>
        periodLabel(periodContaining(PeriodKind.week, day), today, locale);

    test('en_US pins (decision 29)', () {
      expect(week('2026-11-23'), 'Nov 23 – Nov 29');
      expect(week('2026-11-30'), 'Nov 30 – Dec 6');
      expect(week('2026-12-28'), 'Dec 28, 2026 – Jan 3, 2027');
      expect(periodLabel(periodContaining(PeriodKind.month, '2026-11-01'), s1Today, 'en_US'), 'November 2026');
    });

    test('a week in another year carries the year on both ends', () {
      expect(week('2025-03-05'), 'Mar 3, 2025 – Mar 9, 2025');
    });

    test('en_GB puts the day first', () {
      expect(week('2026-11-30', locale: 'en_GB'), '30 Nov – 6 Dec');
    });

    test('device locale shapes work, and an unknown locale falls back to en_US', () {
      expect(week('2026-11-30', locale: 'en-GB'), week('2026-11-30', locale: 'en_GB'));
      expect(week('2026-11-30', locale: 'xx_YY'), 'Nov 30 – Dec 6');
    });
  });

  group('rules', () {
    Summary run(List<SummaryEntry> entries, {int? plan, PeriodKind kind = PeriodKind.week, String day = s1Today}) => summarize(
      period: periodContaining(kind, day),
      today: s1Today,
      entries: entries,
      planMinor: plan,
      locale: 'en_US',
      categoryLabel: label,
    );

    test('equal amounts sort by label', () {
      final s = run(const [
        SummaryEntry(type: 'spent', amountMinor: 1000, category: 'transport', localDate: '2026-12-01'),
        SummaryEntry(type: 'spent', amountMinor: 1000, category: 'groceries', localDate: '2026-12-01'),
        SummaryEntry(type: 'spent', amountMinor: 1000, category: 'fun', localDate: '2026-12-01'),
      ]);
      expect(s.categories.map((r) => r.id), ['fun', 'groceries', 'transport']); // Fun, Groceries, Transport
      expect(s.categories.map((r) => r.percent), [33, 33, 33]);
    });

    test('saves never make a category row; only categories with spends appear', () {
      final s = run(const [
        SummaryEntry(type: 'saved', amountMinor: 1000, localDate: '2026-12-01'),
        SummaryEntry(type: 'spent', amountMinor: 500, category: 'food', localDate: '2026-12-01'),
      ]);
      expect(s.categories, const [CategoryRow('food', 500, 100)]);
    });

    test('the worth card hides when no spend in the period has a feeling', () {
      final s = run(const [SummaryEntry(type: 'spent', amountMinor: 500, category: 'food', localDate: '2026-12-01')]);
      expect(s.showWorth, isFalse);
    });

    test('the plan bar caps at 100 and starts at 0', () {
      final over = run(const [SummaryEntry(type: 'spent', amountMinor: 40000, category: 'home', localDate: '2026-12-01')], plan: s1Plan);
      expect(over.planPercent, 100);
      final none = run(const [SummaryEntry(type: 'saved', amountMinor: 100, localDate: '2026-12-01')], plan: s1Plan);
      expect(none.planPercent, 0);
      expect(run(s1, plan: null).planPercent, isNull, reason: 'no plan, no bar');
    });

    test('no entries at all: both arrows disabled, the period is empty', () {
      final s = run(const []);
      expect(s.hasPrev, isFalse);
      expect(s.hasNext, isFalse);
      expect(s.isEmpty, isTrue);
      expect(s.categories, isEmpty);
    });

    SummaryEntry spend(String category, int minor) =>
        SummaryEntry(type: 'spent', amountMinor: minor, category: category, localDate: '2026-12-01');
    int total(Summary s) => s.categories.fold<int>(0, (t, row) => t + row.percent);

    test('largest remainder: floors of 38, 27, 19, 12 and 1 (97) become 100', () {
      // Exact shares 38.8, 27.7, 19.6, 12.5 and 1.4: the 3 missing points go to
      // the 3 largest remainders.
      final s = run([
        spend('home', 3880),
        spend('food', 2770),
        spend('groceries', 1960),
        spend('transport', 1250),
        spend('fun', 140),
      ]);
      expect(s.categories.map((r) => r.percent), [39, 28, 20, 12, 1]);
      expect(total(s), 100);
      expect(s.categories.where((r) => r.underOne), isEmpty);
    });

    test('three equal thirds: 34, 33, 33, the extra point first in display order', () {
      final s = run([spend('home', 100), spend('fun', 100), spend('food', 100)]);
      expect(s.categories, const [
        CategoryRow('food', 100, 34),
        CategoryRow('fun', 100, 33),
        CategoryRow('home', 100, 33),
      ]);
    });

    test('one category: 100', () {
      expect(run([spend('gifts', 7)]).categories, const [CategoryRow('gifts', 7, 100)]);
    });

    test('shares under 1% show as "<1%" (percent 0); the rest add up to 100', () {
      // 40.00 home, 30.01 food, then seven categories of 0.20 each: about
      // 0.3% of 71.41 each.
      final s = run([
        spend('home', 4000),
        spend('food', 3001),
        for (final id in ['groceries', 'transport', 'shopping', 'fun', 'health', 'gifts', 'other']) spend(id, 20),
      ]);
      final under = s.categories.where((r) => r.underOne).toList();
      expect(under.map((r) => r.id), ['fun', 'gifts', 'groceries', 'health', 'other', 'shopping', 'transport']);
      expect(under.map((r) => r.percent).toSet(), {0});
      // Exact 56.01 and 42.02: floors 56 and 42, the 2 missing points one each.
      expect(s.categories.take(2), const [CategoryRow('home', 4000, 57), CategoryRow('food', 3001, 43)]);
      expect(total(s), 100);
      // Exactly 1% is not under 1%.
      final one = run([spend('home', 99), spend('food', 1)]);
      expect(one.categories, const [CategoryRow('home', 99, 99), CategoryRow('food', 1, 1)]);
      expect(one.categories.last.underOne, isFalse);
    });

    test('more missing points than rows of 1% or more: round and round in remainder order', () {
      // 30.00 and 20.00, then 150 categories of 0.50: 24% and 16% exactly,
      // 150 × 0.4% under 1%, so 60 points to share between 2 rows.
      final ids = ['big-a', 'big-b', for (var i = 0; i < 150; i++) 'tiny-${i.toString().padLeft(3, '0')}'];
      final s = summarize(
        period: periodContaining(PeriodKind.week, s1Today),
        today: s1Today,
        entries: [spend('big-a', 3000), spend('big-b', 2000), for (final id in ids.skip(2)) spend(id, 50)],
        planMinor: null,
        locale: 'en_US',
        categoryLabel: (id) => id,
      );
      expect(s.categories.take(2), const [CategoryRow('big-a', 3000, 54), CategoryRow('big-b', 2000, 46)]);
      expect(s.categories.skip(2).every((r) => r.underOne), isTrue);
      expect(total(s), 100);
    });

    test('the shown percents add up to 100, never below the floor, the missing points spread evenly; exact past 2^53', () {
      final r = Random(33);
      for (var i = 0; i < 2000; i++) {
        final entries = [
          for (final id in labels.keys)
            if (r.nextBool()) spend(id, 1 + r.nextInt(1 << 30) * 1000),
        ];
        final s = run(entries);
        if (entries.isEmpty) {
          expect(s.categories, isEmpty);
          continue;
        }
        expect(total(s), 100, reason: '$entries');
        final spent = BigInt.from(s.spentMinor);
        int floor(CategoryRow row) => (BigInt.from(row.amountMinor) * BigInt.from(100) ~/ spent).toInt();
        final shown = s.categories.where((row) => !row.underOne).toList();
        final missing = 100 - shown.fold<int>(0, (t, row) => t + floor(row));
        // One point each, and round again only if more are missing than rows.
        final most = (missing + shown.length - 1) ~/ shown.length;
        for (final row in s.categories) {
          expect(row.underOne, BigInt.from(row.amountMinor) * BigInt.from(100) < spent, reason: '$row');
          if (row.underOne) continue;
          expect(row.percent - floor(row), inInclusiveRange(0, most), reason: '$row of ${s.spentMinor}');
        }
      }
      final huge = run([
        for (var i = 0; i < 9000; i++) spend('home', 999999999999),
        spend('food', 999999999999),
      ]);
      expect(huge.categories.map((r) => r.percent), [100, 0]);
      expect(huge.categories.map((r) => r.underOne), [false, true]);
    });
  });
}
