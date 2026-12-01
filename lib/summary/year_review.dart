// Feature 45, the year in review: from 1 December to 15 January, a few cards
// about the calendar year (in January, the year before), worked out on the
// phone from the journal alone. Only good, true facts: no comparison with
// anyone, nothing about the days nothing was noted, never a spending total.
// A card whose facts are thin is left out, never shown empty.
//
// Here every entry of the year counts as the person's own, a repeat's too:
// it's money they chose to track. A take-out is never a save: what was put
// aside is the saves less the take-outs, and never below 0. Integers only;
// each entry counts on its own local day, and a goal's reached time is dated
// in the phone's zone.

import '../core/clock.dart';
import '../goal/goal_progress.dart';
import '../journal/entry.dart';
import '../journal/goal.dart';

/// The review shows from 1 December through this day of January.
const reviewLastJanuaryDay = 15;

/// A review needs at least this many entries in its year.
const reviewMinEntries = 10;

/// The worth-it card needs a category with at least this many "worth it"
/// spends.
const reviewMinWorth = 3;

/// With no goal reached, the goal card needs an active goal at least this
/// far along (whole percent).
const reviewMinGoalPercent = 10;

/// A month can be the calmest one with at least this many feelings marked.
const reviewMinFeelings = 5;

/// The year reviewed on [today], the phone's date: in December, that year;
/// from 1 to 15 January, the year before; on any other day, none.
int? reviewYearOn(DateTime today) {
  if (today.month == DateTime.december) return today.year;
  if (today.month == DateTime.january && today.day <= reviewLastJanuaryDay) {
    return today.year - 1;
  }
  return null;
}

/// The year whose review shows on [today]: [reviewYearOn]'s, once [entries]
/// hold at least [reviewMinEntries] of that year (a repeat's count too).
/// Null otherwise, and nothing says why.
int? reviewYearFor({
  required DateTime today,
  required Iterable<Entry> entries,
}) {
  final year = reviewYearOn(today);
  if (year == null) return null;
  final prefix = _yearPrefix(year);
  var count = 0;
  for (final e in entries) {
    if (e.localDate.startsWith(prefix)) count++;
    if (count >= reviewMinEntries) return year;
  }
  return null;
}

/// The review's cards, in their order; [YearReview.cards] says which apply.
enum ReviewCard {
  intro('intro'),
  noted('noted'),
  saved('saved'),
  worth('worth'),
  goalsReached('goals'),
  goalProgress('goal-progress'),
  calm('calm'),
  thanks('thanks');

  const ReviewCard(this.id);

  /// The card's id stem (`yir-card-<id>`, the goldens' state), never
  /// translated.
  final String id;
}

/// An active goal on its way: its name, and how far along it is now in
/// whole percent (floored, as its rainbow shows it).
class ReviewGoal {
  const ReviewGoal(this.name, this.percent);

  final String name;
  final int percent;

  @override
  bool operator ==(Object other) =>
      other is ReviewGoal && other.name == name && other.percent == percent;

  @override
  int get hashCode => Object.hash(name, percent);

  @override
  String toString() => 'ReviewGoal($name, $percent%)';
}

/// One year's facts, each kept only where it's true and good to say.
class YearReview {
  const YearReview({
    required this.year,
    required this.pigName,
    required this.entries,
    required this.days,
    required this.savedMinor,
    required this.worthCategoryId,
    required this.worthCount,
    required this.goalsReached,
    required this.goalProgress,
    required this.calmMonth,
  });

  /// The calendar year reviewed.
  final int year;

  /// The pig's name; null when it has none.
  final String? pigName;

  /// Every entry dated in the year: spends, saves and take-outs, a repeat's
  /// too.
  final int entries;

  /// The days of the year with at least one entry.
  final int days;

  /// The year's saves less its take-outs, at their home amounts; never below
  /// 0, and 0 leaves its card out.
  final int savedMinor;

  /// The category (a built-in's id or one of your own) with strictly the
  /// most "worth it" spends, at least [reviewMinWorth]; null leaves its card
  /// out (fewer, or a tie: neither is the most).
  final String? worthCategoryId;

  /// That category's "worth it" spends (0 without one).
  final int worthCount;

  /// The names of the goals reached in the year, by the phone's date, in the
  /// order they were reached.
  final List<String> goalsReached;

  /// With no goal reached in the year: the active goal furthest along, from
  /// [reviewMinGoalPercent] (the oldest of equals); else null.
  final ReviewGoal? goalProgress;

  /// The calmest month, as its first day: of the months with at least
  /// [reviewMinFeelings] feelings marked, the one with the highest share of
  /// "worth it" (a tie goes to the later month), and some "worth it" in it;
  /// null leaves its card out.
  final DateTime? calmMonth;

  /// The cards that apply, in order. The first, the entries noted and the
  /// last always do.
  List<ReviewCard> get cards => [
    ReviewCard.intro,
    ReviewCard.noted,
    if (savedMinor > 0) ReviewCard.saved,
    if (worthCategoryId != null) ReviewCard.worth,
    if (goalsReached.isNotEmpty)
      ReviewCard.goalsReached
    else if (goalProgress != null)
      ReviewCard.goalProgress,
    if (calmMonth != null) ReviewCard.calm,
    // Card 7 joins here once the wait-a-day list (feature 35) ships: "You
    // let go of N wants. That's X you kept.", from one want let go in the
    // year, with its two facts (the count, the amount kept) in this class.
    ReviewCard.thanks,
  ];
}

/// [year]'s review from the whole journal ([entries] and [goals], any year):
/// a goal's reached time is dated in [zone], and an active goal's progress
/// counts everything that names it, as its rainbow does.
YearReview yearReview({
  required int year,
  required List<Entry> entries,
  required List<Goal> goals,
  required String zone,
  String? pigName,
}) {
  final prefix = _yearPrefix(year);
  var count = 0;
  final days = <String>{};
  var saved = 0;
  var takenOut = 0;
  final worth = <String, int>{};
  // Each month's "worth it" spends and feelings marked, index 1 to 12.
  final worthIn = List<int>.filled(13, 0);
  final feltIn = List<int>.filled(13, 0);
  for (final e in entries) {
    if (!e.localDate.startsWith(prefix)) continue;
    count++;
    days.add(e.localDate);
    if (e.type == EntryType.saved) {
      saved += e.homeMinor;
    } else if (e.type == EntryType.withdraw) {
      takenOut += e.homeMinor;
    } else if (e.feeling case final feeling?) {
      final month = e.date.month;
      feltIn[month]++;
      if (feeling == Feeling.worthIt) {
        worthIn[month]++;
        final id = e.categoryId;
        if (id != null) worth[id] = (worth[id] ?? 0) + 1;
      }
    }
  }

  // The category with strictly the most "worth it" spends.
  String? worthId;
  var worthTop = 0;
  var tied = false;
  for (final MapEntry(:key, :value) in worth.entries) {
    if (value > worthTop) {
      worthId = key;
      worthTop = value;
      tied = false;
    } else if (value == worthTop) {
      tied = true;
    }
  }
  if (tied || worthTop < reviewMinWorth) worthId = null;

  final reached = [
    for (final g in goals)
      if (g.reachedAt case final at?
          when Clock.localDateOf(at, zone).year == year)
        g,
  ]..sort((a, b) => a.reachedAt!.compareTo(b.reachedAt!));

  ReviewGoal? progress;
  if (reached.isEmpty) {
    final active = [
      for (final g in goals)
        if (g.status == GoalStatus.active) g,
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    for (final g in active) {
      final percent = goalPercent(
        progressMinor: _goalProgress(g, entries),
        targetMinor: g.targetMinor,
      );
      if (percent >= reviewMinGoalPercent &&
          (progress == null || percent > progress.percent)) {
        progress = ReviewGoal(g.name, percent);
      }
    }
  }

  // The calmest month. Shares compare crosswise, in integers: this month's
  // worth-it count times the best one's feelings against the reverse; at
  // equal shares, the later month wins.
  DateTime? calm;
  var calmWorth = 0;
  var calmFelt = 0;
  for (var month = 1; month <= 12; month++) {
    final felt = feltIn[month];
    final worthIt = worthIn[month];
    if (felt < reviewMinFeelings || worthIt == 0) continue;
    if (calm == null || worthIt * calmFelt >= calmWorth * felt) {
      calm = DateTime(year, month);
      calmWorth = worthIt;
      calmFelt = felt;
    }
  }

  final net = saved - takenOut;
  return YearReview(
    year: year,
    pigName: pigName,
    entries: count,
    days: days.length,
    savedMinor: net > 0 ? net : 0,
    worthCategoryId: worthId,
    worthCount: worthId == null ? 0 : worthTop,
    goalsReached: [for (final g in reached) g.name],
    goalProgress: progress,
    calmMonth: calm,
  );
}

/// The review to show on [today] (the phone's date): [reviewYearFor]'s
/// year's, or null.
YearReview? yearReviewOn({
  required DateTime today,
  required List<Entry> entries,
  required List<Goal> goals,
  required String zone,
  String? pigName,
}) {
  final year = reviewYearFor(today: today, entries: entries);
  return year == null
      ? null
      : yearReview(
          year: year,
          entries: entries,
          goals: goals,
          zone: zone,
          pigName: pigName,
        );
}

/// What [goal] holds now, as the journal counts it (JournalStore's
/// goalProgress): what was already saved, plus its saves, less what was
/// taken out of it; never below 0.
int _goalProgress(Goal goal, List<Entry> entries) {
  var sum = goal.startMinor;
  for (final e in entries) {
    if (e.goalId != goal.id) continue;
    if (e.type == EntryType.saved) sum += e.homeMinor;
    if (e.type == EntryType.withdraw) sum -= e.homeMinor;
  }
  return sum < 0 ? 0 : sum;
}

/// "2026-": the start of every local date in [year].
String _yearPrefix(int year) => '${year.toString().padLeft(4, '0')}-';
