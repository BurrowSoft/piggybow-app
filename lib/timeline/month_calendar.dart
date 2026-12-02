import 'package:flutter/foundation.dart';

import '../core/clock.dart' show parseWireDate, wireDate;
import '../journal/entry.dart';
import '../summary/summary.dart' show PeriodKind, periodContaining;

/// One day of the month calendar (feature 36): whether the person noted it,
/// which feelings its spends were given, and where it sits against today.
/// A day with nothing noted has none of it: nothing marks it.
@immutable
class CalendarDay {
  const CalendarDay({
    required this.date,
    required this.noted,
    required this.markedNothing,
    required this.hasEntries,
    required this.felt,
    required this.isToday,
    required this.future,
  });

  /// The day, a wire date.
  final String date;

  /// Noted, as "You noted N days" counts: one of the person's own entries,
  /// or "Nothing today". A repeat's entries alone don't make it noted.
  final bool noted;

  /// Marked "Nothing today" (feature 27).
  final bool markedNothing;

  /// Any entry, a repeat's too: the day's sheet lists them.
  final bool hasEntries;

  /// How many of the day's spends were given each feeling: only the
  /// feelings that were, in the Add sheet's order. Never a majority.
  final Map<Feeling, int> felt;
  final bool isToday;

  /// After today: still to come.
  final bool future;
}

/// The month that holds [month] (any wire date in it) as weeks, Monday to
/// Sunday as the app's weeks run: each slot a day of that month, or null
/// for a day of the month before or after. Worked out from [entries] and
/// [nothingDays]; nothing is stored.
List<List<CalendarDay?>> monthWeeks({
  required String month,
  required String today,
  required List<Entry> entries,
  required Set<String> nothingDays,
}) {
  final period = periodContaining(PeriodKind.month, month);
  final own = <String>{};
  final any = <String>{};
  final felt = <String, Map<Feeling, int>>{};
  for (final e in entries) {
    final day = e.localDate;
    if (!period.contains(day)) continue;
    any.add(day);
    if (!e.auto) own.add(day);
    final feeling = e.feeling;
    if (e.type == EntryType.spent && feeling != null) {
      final counts = felt[day] ??= {};
      counts[feeling] = (counts[feeling] ?? 0) + 1;
    }
  }
  final first = parseWireDate(period.start)!;
  final last = parseWireDate(period.end)!;
  final slots = <CalendarDay?>[
    for (var i = DateTime.monday; i < first.weekday; i++) null,
    for (
      var d = first;
      !d.isAfter(last);
      d = DateTime(d.year, d.month, d.day + 1)
    )
      _day(wireDate(d), today, own, any, nothingDays, felt),
  ];
  while (slots.length % DateTime.daysPerWeek != 0) {
    slots.add(null);
  }
  return [
    for (var i = 0; i < slots.length; i += DateTime.daysPerWeek)
      slots.sublist(i, i + DateTime.daysPerWeek),
  ];
}

CalendarDay _day(
  String date,
  String today,
  Set<String> own,
  Set<String> any,
  Set<String> nothingDays,
  Map<String, Map<Feeling, int>> felt,
) {
  final marked = nothingDays.contains(date);
  final counts = felt[date] ?? const {};
  return CalendarDay(
    date: date,
    noted: own.contains(date) || marked,
    markedNothing: marked,
    hasEntries: any.contains(date),
    felt: {
      for (final f in Feeling.values)
        if (counts[f] case final n?) f: n,
    },
    isToday: date == today,
    future: date.compareTo(today) > 0,
  );
}

/// The first month the calendar goes back to (its first day, a wire date):
/// the month of the oldest entry or "Nothing today" day; null with neither.
String? firstCalendarMonth({
  required List<Entry> entries,
  required Set<String> nothingDays,
}) {
  String? oldest;
  for (final day in [for (final e in entries) e.localDate, ...nothingDays]) {
    if (oldest == null || day.compareTo(oldest) < 0) oldest = day;
  }
  return oldest == null ? null : periodContaining(PeriodKind.month, oldest).start;
}
