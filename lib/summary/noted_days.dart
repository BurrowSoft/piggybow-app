import '../journal/entry.dart';
import 'summary.dart' show Period;

/// Feature 6, the days noted this week: Home's This week card says how many
/// different days of [period] have at least one entry of any type, by each
/// entry's own day ([localDates]). It never counts or mentions the days
/// without one.
int notedDays(Iterable<String> localDates, Period period) => {
  for (final day in localDates)
    if (period.contains(day)) day,
}.length;

/// [notedDays] over the person's own [entries]: a repeat's entries weren't
/// noted by them, so their days don't count. The days noted "Nothing today"
/// ([nothingDays], feature 27) count too: noted, with no money.
int ownNotedDays(
  Iterable<Entry> entries,
  Period period, {
  Iterable<String> nothingDays = const [],
}) => notedDays([
  for (final e in entries)
    if (!e.auto) e.localDate,
  ...nothingDays,
], period);

/// [ownNotedDays] with no period: every day the person has noted something
/// on, ever. The store's rating prompt asks on the 30th.
int ownNotedDaysEver(Iterable<Entry> entries) => {
  for (final e in entries)
    if (!e.auto) e.localDate,
}.length;

/// The line shows from this many days; with fewer, the card says nothing.
const notedDaysMin = 2;

/// Feature 27: Home's This week card offers "Nothing today" from this hour
/// on the phone's clock (Home reads again then).
const nothingTodayFrom = 18;

/// Whether Home's This week card offers "Nothing today": from
/// [nothingTodayFrom] on the phone's clock ([localHour]), on a [today]
/// (YYYY-MM-DD) with no entry of any kind (none a repeat added either) that
/// isn't noted that way already ([nothingDays]).
bool offersNothingToday({
  required int localHour,
  required String today,
  required Iterable<Entry> entries,
  required Set<String> nothingDays,
}) =>
    localHour >= nothingTodayFrom &&
    !nothingDays.contains(today) &&
    !entries.any((e) => e.localDate == today);
