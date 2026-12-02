import 'package:flutter/foundation.dart';

import '../journal/entry.dart';

/// One day of the month calendar (feature 36). Not built yet (tests first).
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

  final String date;
  final bool noted;
  final bool markedNothing;
  final bool hasEntries;
  final Map<Feeling, int> felt;
  final bool isToday;
  final bool future;
}

List<List<CalendarDay?>> monthWeeks({
  required String month,
  required String today,
  required List<Entry> entries,
  required Set<String> nothingDays,
}) => throw UnimplementedError('feature 36');

String? firstCalendarMonth({
  required List<Entry> entries,
  required Set<String> nothingDays,
}) => throw UnimplementedError('feature 36');
