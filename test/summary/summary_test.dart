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
      expect(s.categories.map((r) => r.percent), [33, 33, 33], reason: 'equal amounts, equal percents');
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

    test('equal amounts show equal percents: three thirds are 33, 33, 33 (99 in all)', () {
      final s = run([spend('home', 100), spend('fun', 100), spend('food', 100)]);
      expect(s.categories, const [
        CategoryRow('food', 100, 33),
        CategoryRow('fun', 100, 33),
        CategoryRow('home', 100, 33),
      ]);
      // Nine equal: 11% each, never one 12% that would look bigger.
      final nine = run([for (final id in labels.keys) spend(id, 2500)]);
      expect(nine.categories.map((r) => r.percent), List.filled(9, 11));
      expect(total(nine), 99);
    });

    test('different amounts that share a remainder go one by one, in display order', () {
      // 65.0, 22.5 and 12.5: one point missing, to 22.5 (shown first).
      expect(run([spend('home', 650), spend('food', 225), spend('fun', 125)]).categories, const [
        CategoryRow('home', 650, 65),
        CategoryRow('food', 225, 23),
        CategoryRow('fun', 125, 12),
      ]);
    });

    test('a group of equal amounts that the points left cannot cover stops the handing out', () {
      // 39.2, 30.4 and 30.4: one point missing; the two 30.4s can't both
      // have it, and 39.2's smaller remainder never goes before them.
      final s = run([spend('home', 392), spend('food', 304), spend('fun', 304)]);
      expect(s.categories, const [
        CategoryRow('home', 392, 39),
        CategoryRow('food', 304, 30),
        CategoryRow('fun', 304, 30),
      ]);
      expect(total(s), 99);
    });

    test('one category: 100', () {
      expect(run([spend('gifts', 7)]).categories, const [CategoryRow('gifts', 7, 100)]);
    });

    test('shares under 1% show as "<1%" (percent 0); their points go to no one', () {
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
      // Exact 56.01 and 42.02, round(98.04) = 98: nothing missing; the "<1%"
      // rows are the gap to 100.
      expect(s.categories.take(2), const [CategoryRow('home', 4000, 56), CategoryRow('food', 3001, 42)]);
      expect(total(s), 98);
      // Exactly 1% is not under 1%.
      final one = run([spend('home', 99), spend('food', 1)]);
      expect(one.categories, const [CategoryRow('home', 99, 99), CategoryRow('food', 1, 1)]);
      expect(one.categories.last.underOne, isFalse);
    });

    test('48.3% and 48.2% next to seven "<1%": 49 and 48, never 50 and 50', () {
      final s = run([
        spend('home', 483),
        spend('food', 482),
        for (final id in ['groceries', 'transport', 'shopping', 'fun', 'health', 'gifts', 'other']) spend(id, 5),
      ]);
      // round(96.5) = 97: one point missing, to the larger remainder.
      expect(s.categories.take(2), const [CategoryRow('home', 483, 49), CategoryRow('food', 482, 48)]);
      expect(s.categories.skip(2).every((r) => r.underOne), isTrue);
      expect(s.categories.skip(2), hasLength(7));
      expect(total(s), 97);
    });

    test('an exact whole share never moves, even with "<1%" rows beside it', () {
      // 50%, 30% and 19% exactly, then six shares of under 0.2%: 50 + 30 + 19.
      final s = run([
        spend('home', 5000),
        spend('food', 3000),
        spend('groceries', 1900),
        for (final (id, minor) in [('transport', 16), ('shopping', 16), ('fun', 17), ('health', 17), ('gifts', 17), ('other', 17)])
          spend(id, minor),
      ]);
      expect(s.categories.take(3), const [
        CategoryRow('home', 5000, 50),
        CategoryRow('food', 3000, 30),
        CategoryRow('groceries', 1900, 19),
      ]);
      expect(total(s), 99);
    });

    test('every percent is its share rounded down or up, equal amounts alike; 100 in all '
        'unless a "<1%" row or a group of equal amounts holds it under; exact past 2^53', () {
      final r = Random(33);
      var withTiny = 0;
      var withTies = 0;
      for (var i = 0; i < 2000; i++) {
        final entries = [
          for (final id in labels.keys)
            if (r.nextBool())
              spend(id, switch (r.nextInt(4)) {
                // A few cents beside amounts of millions: under 1%.
                0 => 1 + r.nextInt(50),
                // One of two round amounts, so some rows are equal.
                1 => 5000000 * (1 + r.nextInt(2)),
                _ => 1 + r.nextInt(1 << 30) * 1000,
              }),
        ];
        final s = run(entries);
        if (entries.isEmpty) {
          expect(s.categories, isEmpty);
          continue;
        }
        final spent = BigInt.from(s.spentMinor);
        for (final row in s.categories) {
          final scaled = BigInt.from(row.amountMinor) * BigInt.from(100);
          final floor = (scaled ~/ spent).toInt();
          final ceil = scaled.remainder(spent) == BigInt.zero ? floor : floor + 1;
          expect(row.underOne, scaled < spent, reason: '$row of ${s.spentMinor}');
          expect(row.percent, row.underOne ? 0 : inInclusiveRange(floor, ceil), reason: '$row of ${s.spentMinor}');
          for (final other in s.categories) {
            if (other.amountMinor == row.amountMinor) {
              expect(other.percent, row.percent, reason: 'equal amounts: $row, $other');
            }
          }
        }
        final tiny = s.categories.any((row) => row.underOne);
        final amounts = [for (final row in s.categories) row.amountMinor];
        final ties = amounts.toSet().length < amounts.length;
        if (tiny) withTiny++;
        if (ties) withTies++;
        if (tiny || ties) {
          expect(total(s), lessThanOrEqualTo(100), reason: '$entries');
        } else {
          expect(total(s), 100, reason: '$entries');
        }
      }
      expect(withTiny, greaterThan(100), reason: 'the sweep reaches "<1%" rows');
      expect(withTies, greaterThan(100), reason: 'the sweep reaches equal amounts');
      final huge = run([
        for (var i = 0; i < 9000; i++) spend('home', 999999999999),
        spend('food', 999999999999),
      ]);
      // 99.99%: round(99.99) = 100.
      expect(huge.categories.map((r) => r.percent), [100, 0]);
      expect(huge.categories.map((r) => r.underOne), [false, true]);
    });
  });
}
