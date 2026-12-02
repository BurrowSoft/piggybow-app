// The store's rating prompt's rules: when the app may ask. What asks is a happy moment (a goal
// reached, the 30th noted day: lib/features/rating/rating_prompt.dart); whether the store's dialog
// then shows is the store's own call.

import '../core/clock.dart';

/// The app must be this old first: 14 calendar days from the day it was first seen.
const int ratingMinAgeDays = 14;

/// At most one ask in this many calendar days.
const int ratingGapDays = 90;

/// The noted day that asks: the 30th day with something noted on it.
const int ratingNotedDay = 30;

/// The day [nowUtc] falls on in [zone] (`YYYY-MM-DD`): how the two dates are kept.
String ratingDay(DateTime nowUtc, String zone) => wireDate(Clock.localDateOf(nowUtc, zone));

/// Whether the app may ask at [nowUtc]: only once [ratingMinAgeDays] days have passed since
/// [firstSeen], and only if it never asked or [ratingGapDays] days have passed since [lastAsked].
/// Days are calendar days in [zone], the phone's own, as "today" is everywhere: never 24-hour
/// spans, never UTC. No [firstSeen] (or one that can't be read): not yet.
bool mayAskForRating({
  required DateTime nowUtc,
  required String zone,
  required String? firstSeen,
  required String? lastAsked,
}) {
  final today = Clock.localDateOf(nowUtc, zone);
  final first = parseWireDate(firstSeen);
  if (first == null || today.isBefore(addDays(first, ratingMinAgeDays))) return false;
  final last = parseWireDate(lastAsked);
  return last == null || !today.isBefore(addDays(last, ratingGapDays));
}
