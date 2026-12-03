import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/repeat/repeat.dart' show RepeatSchedule;
import 'package:piggybow/theme/feeling_marks.dart';
import 'package:piggybow/theme/palettes.dart';
import 'package:piggybow/theme/theme.dart';
import 'package:piggybow/timeline/month_calendar.dart';

import 'helpers.dart' show MovableClock;

/// The month calendar (feature 36): each day of a month, Monday-first, with
/// whether the person noted it (their own entries, or "Nothing today"),
/// which feelings its spends were given, and whether it's today or still
/// to come. A day with nothing noted is plain: nothing marks it. Nothing is
/// stored. (Tests run on Friday 2 October 2026.)
void main() {
  late JournalStore store;
  var ids = 0;
  const today = '2026-10-02';

  setUp(() async {
    ids = 0;
    store = await JournalStore.inMemory(
      clock: MovableClock(DateTime.utc(2026, 10, 2, 2)),
      newId: () => 'e${++ids}',
    );
    await store.setCurrency('THB');
  });

  tearDown(() => store.close());

  Future<Entry> spend(String day, {Feeling? feeling}) => store.addEntry(
    type: EntryType.spent,
    amountMinor: 1000,
    currency: 'THB',
    localDate: day,
    category: SpendCategory.food,
    feeling: feeling,
  );

  Future<List<List<CalendarDay?>>> weeks(String month) async =>
      monthWeeks(
        month: month,
        today: today,
        entries: await store.entries(),
        nothingDays: await store.nothingDays(),
      );

  CalendarDay day(List<List<CalendarDay?>> weeks, String date) =>
      weeks.expand((w) => w).whereType<CalendarDay>().firstWhere(
        (d) => d.date == date,
      );

  test('October 2026, Monday first: it starts on a Thursday and ends on a '
      'Saturday; the days of other months are empty slots', () async {
    final october = await weeks('2026-10-02');
    expect(october, hasLength(5));
    for (final w in october) {
      expect(w, hasLength(7));
    }
    expect(october.first.take(3), everyElement(isNull));
    expect(october.first[3]!.date, '2026-10-01');
    expect(october.first[6]!.date, '2026-10-04');
    expect(october.last[5]!.date, '2026-10-31');
    expect(october.last[6], isNull);
    expect(
      [for (final w in october) ...w.whereType<CalendarDay>()],
      hasLength(31),
    );
  });

  test('noted: your own entries or "Nothing today"; a repeat\'s entries '
      "alone aren't noted but still there; a day with nothing is plain",
      () async {
    await spend('2026-09-10');
    await store.markNothingDay('2026-09-12');
    await store.addEntry(
      type: EntryType.spent,
      amountMinor: 50000,
      currency: 'THB',
      localDate: '2026-08-20',
      category: SpendCategory.home,
      repeat: const RepeatSchedule.monthly(20),
      today: '2026-08-20',
    );
    final added = await store.catchUpRepeats(today: today);
    expect(added.single.localDate, '2026-09-20');
    final september = await weeks('2026-09-15');

    final own = day(september, '2026-09-10');
    expect((own.noted, own.markedNothing, own.hasEntries), (true, false, true));

    final marked = day(september, '2026-09-12');
    expect(
      (marked.noted, marked.markedNothing, marked.hasEntries),
      (true, true, false),
    );

    final repeat = day(september, '2026-09-20');
    expect((repeat.noted, repeat.hasEntries), (false, true));

    final plain = day(september, '2026-09-11');
    expect(
      (plain.noted, plain.markedNothing, plain.hasEntries),
      (false, false, false),
    );
    expect(plain.felt, isEmpty);
    expect(plain.future, isFalse);
    expect(plain.isToday, isFalse);
  });

  test("the feelings a day's spends were given, each counted, in the Add "
      "sheet's order; saves and spends with no feeling don't count", () async {
    await spend('2026-10-01', feeling: Feeling.notSure);
    await spend('2026-10-01', feeling: Feeling.worthIt);
    await spend('2026-10-01', feeling: Feeling.worthIt);
    await spend('2026-10-01');
    await store.addEntry(
      type: EntryType.saved,
      amountMinor: 5000,
      currency: 'THB',
      localDate: '2026-10-01',
    );
    await spend('2026-10-02', feeling: Feeling.notReally);
    final october = await weeks('2026-10-02');
    final first = day(october, '2026-10-01');
    expect(first.felt, {Feeling.worthIt: 2, Feeling.notSure: 1});
    expect(first.felt.keys.toList(), [Feeling.worthIt, Feeling.notSure]);
    expect(day(october, '2026-10-02').felt, {Feeling.notReally: 1});
  });

  test("today is today; the days after it are still to come; another "
      "month's entries never show", () async {
    await spend('2026-09-30', feeling: Feeling.worthIt);
    final october = await weeks('2026-10-02');
    expect(day(october, '2026-10-02').isToday, isTrue);
    expect(day(october, '2026-10-02').future, isFalse);
    expect(day(october, '2026-10-01').future, isFalse);
    expect(day(october, '2026-10-03').future, isTrue);
    expect(day(october, '2026-10-31').future, isTrue);
    expect(
      [
        for (final w in october)
          for (final d in w.whereType<CalendarDay>())
            if (d.hasEntries || d.felt.isNotEmpty) d.date,
      ],
      isEmpty,
    );
  });

  test('it goes back to the month of the oldest entry or "Nothing today", '
      'and has nowhere to go with neither', () async {
    expect(
      firstCalendarMonth(entries: const [], nothingDays: const {}),
      isNull,
    );
    await spend('2026-09-03');
    await store.markNothingDay('2026-08-17');
    expect(
      firstCalendarMonth(
        entries: await store.entries(),
        nothingDays: await store.nothingDays(),
      ),
      '2026-08-01',
    );
  });

  group("the feelings' marks", () {
    double luminance(Color c) {
      double ch(double v) => v <= 0.03928
          ? v / 12.92
          : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
      return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
    }

    double contrast(Color a, Color b) {
      final la = luminance(a), lb = luminance(b);
      return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
    }

    test('the same in every theme, at least 3:1 on the page in all four '
        'themes, light and dark', () {
      for (final b in Brightness.values) {
        for (final p in <PlusPalette?>[null, ...PlusPalette.values]) {
          final page = buildTheme(b, plusPalette: p).scaffoldBackgroundColor;
          for (final f in Feeling.values) {
            expect(
              contrast(feelingMarkColor(f, b), page),
              greaterThanOrEqualTo(3),
              reason: '$f on ${p ?? 'strawberry'} $b',
            );
          }
        }
      }
    });

    test('never red, and three different colours', () {
      for (final b in Brightness.values) {
        final colours = {for (final f in Feeling.values) feelingMarkColor(f, b)};
        expect(colours, hasLength(3));
        for (final c in colours) {
          final hue = HSVColor.fromColor(c).hue;
          expect(
            hue > 25 && hue < 330,
            isTrue,
            reason: 'hue $hue is in the reds',
          );
        }
      }
    });
  });
}
