// Feature 31, gentle milestones: once each, the person's 10th, 50th, 100th,
// 250th and 500th entry, their first save, and one month since their first
// entry. Home's pig is delighted and says so, for that visit. Never a count
// of days, never a streak. Pure: the journal keeps which were celebrated
// (JournalStore.celebrateMilestones), so none comes twice, not even after a
// restore.
//
// What counts: the person's own entries, every type (spends, saves, money
// taken out, an entry added again), never one a repeat added. A day noted
// "Nothing today" isn't an entry.

/// The gentle milestones, each celebrated once.
enum Milestone {
  notes10('notes_10', 'pigMilestone10'),
  notes50('notes_50', 'pigMilestone50'),
  notes100('notes_100', 'pigMilestone100'),
  notes250('notes_250', 'pigMilestone250'),
  notes500('notes_500', 'pigMilestone500'),
  firstSave('first_save', 'pigMilestoneFirstSave'),
  oneMonth('one_month', 'pigMilestoneMonth');

  const Milestone(this.id, this.lineKey);

  /// As the journal stores it.
  final String id;

  /// The pig's line for it (an ARB key, no placeholders).
  final String lineKey;

  static Milestone? fromId(Object? id) =>
      values.where((m) => m.id == id).firstOrNull;
}

/// The entry counts that are milestones.
const _counts = {
  Milestone.notes10: 10,
  Milestone.notes50: 50,
  Milestone.notes100: 100,
  Milestone.notes250: 250,
  Milestone.notes500: 500,
};

/// Which one shows when one step reaches two: the highest count, then the
/// first save, then the month.
const _shownFirst = [
  Milestone.notes500,
  Milestone.notes250,
  Milestone.notes100,
  Milestone.notes50,
  Milestone.notes10,
  Milestone.firstSave,
  Milestone.oneMonth,
];

/// One of the person's own entries (never one a repeat added), as the
/// milestones count it.
class MilestoneEntry {
  const MilestoneEntry({
    required this.id,
    required this.saved,
    required this.addedOn,
  });

  final String id;

  /// A save (money put aside).
  final bool saved;

  /// The day it was added, on the phone (not the day it's dated).
  final DateTime addedOn;
}

DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// The same day a month after [d], or that month's last day (31 January →
/// 28 or 29 February).
DateTime _monthAfter(DateTime d) {
  final last = DateTime.utc(d.year, d.month + 2, 0);
  final next = DateTime.utc(d.year, d.month + 1);
  return DateTime.utc(next.year, next.month, d.day > last.day ? last.day : d.day);
}

/// The milestones [own] entries have reached by [today] (the phone's date).
Set<Milestone> milestonesReached(Iterable<MilestoneEntry> own, DateTime today) {
  var count = 0;
  var saved = false;
  DateTime? first;
  for (final e in own) {
    count++;
    if (e.saved) saved = true;
    final day = _day(e.addedOn);
    if (first == null || day.isBefore(first)) first = day;
  }
  return {
    for (final MapEntry(key: m, value: n) in _counts.entries)
      if (count >= n) m,
    if (saved) Milestone.firstSave,
    if (first != null && !_day(today).isBefore(_monthAfter(first)))
      Milestone.oneMonth,
  };
}

/// One check (feature 31): the milestones celebrated after it, and the one
/// Home's pig shows now, if any. [celebrated] is what the journal holds:
/// null when nothing was ever checked (a journal from before milestones, or
/// one restored from such a backup), and then what was already reached
/// passes quietly, never shown.
///
/// - After the Add of [added] (an entry id): what that Add reached shows
///   (the count it made, the first save). What was reached otherwise (Add
///   again, money taken out) is marked quietly. The month is left to Home's
///   read.
/// - Without one (Home's read): the month since the first entry shows, on
///   the first read once it has come.
({Set<Milestone> celebrated, Milestone? show}) checkMilestones({
  required List<MilestoneEntry> own,
  required Set<Milestone>? celebrated,
  required DateTime today,
  String? added,
}) {
  final after = milestonesReached(own, today);
  if (added == null) {
    if (celebrated == null) return (celebrated: after, show: null);
    final month =
        after.contains(Milestone.oneMonth) &&
        !celebrated.contains(Milestone.oneMonth);
    return (
      celebrated: {...celebrated, if (month) Milestone.oneMonth},
      show: month ? Milestone.oneMonth : null,
    );
  }
  final before = milestonesReached([
    for (final e in own)
      if (e.id != added) e,
  ], today);
  final known = celebrated ?? before;
  final fresh = after.difference(before).difference(known)
    ..remove(Milestone.oneMonth);
  return (
    celebrated: {
      ...known,
      for (final m in after)
        if (m != Milestone.oneMonth || celebrated == null) m,
    },
    show: _shownFirst.where(fresh.contains).firstOrNull,
  );
}
