// What Home's pig shows, from its state (pig_mood.dart) and the visit: the
// face (its picture, and what TalkBack names) and the line. Pure, like the
// mood.
//
// Feature 7, the face after a spend: a spend that felt "Worth it", added
// with Home on screen, brings the delighted face for a moment; and for the
// rest of that visit, the face never shows lower than it did just before an
// Add onto Home. The lines are the mood's and the reactions' (pigBubbleKey),
// as ever.
//
// Feature 27, Nothing today: on a day noted that way, the pig says it's a
// no-spend day.

import '../challenges/challenges.dart' show ChallengeKind;
import 'milestones.dart';
import 'pig_mood.dart';

/// How long the delighted face lasts after a "Worth it" spend closes onto
/// Home; then the week's face comes back, in one swap.
const worthMoment = Duration(seconds: 3);

/// The higher of [face] and [floor] (sleepy, calm, happy, delighted, lowest
/// first); [face] when there's no floor.
PigMood higherFace(PigMood face, PigMood? floor) =>
    floor != null && floor.index > face.index ? floor : face;

/// What Home's pig shows: its [face], and its line's ARB key and the values
/// for the line's placeholders.
class PigShown {
  const PigShown(this.face, this.lineKey, [this.args = const {}]);

  final PigMood face;
  final String lineKey;
  final Map<String, Object> args;

  @override
  bool operator ==(Object other) =>
      other is PigShown &&
      other.face == face &&
      other.lineKey == lineKey &&
      other.args.length == args.length &&
      args.entries.every((e) => other.args[e.key] == e.value);

  @override
  int get hashCode => Object.hash(
    face,
    lineKey,
    Object.hashAllUnordered(args.entries.map((e) => '${e.key}=${e.value}')),
  );

  @override
  String toString() =>
      'PigShown(${face.name}, $lineKey${args.isEmpty ? '' : ', $args'})';
}

/// The pig on a day noted "Nothing today" (feature 27): it says so, and is
/// at least calm (the day was noted, as an Add of the person's would wake
/// it). A band or the goal reached in the last 24 hours keeps its own line.
PigState pigOnNothingDay(PigState day, {required bool marked}) =>
    marked && !day.isMilestone
        ? PigState(higherFace(day.mood, PigMood.calm), 'pigNothingToday')
        : day;

/// Home's pig from [day], the week's state (pigMood):
///
/// - a gentle [milestone] reached in this visit (feature 31) first: the
///   delighted pig and its line, over everything below;
/// - on a day noted "Nothing today" ([nothingToday]), pigOnNothingDay;
/// - at [night], the night pig, unless something was just added ([lastAdd])
///   or a goal reached (pigAtNight);
/// - the line pigBubbleKey gives: the reaction to what was just added, if
///   anything was;
/// - the face delighted while [moment] lasts: the [worthMoment] after a
///   "Worth it" spend closed onto Home (the night pig too: the reaction wins
///   that visit, so after the moment it's the week's face);
/// - otherwise the state's face, never lower than [hold]: the face Home
///   showed just before this visit's Adds onto it, so a spend that leaves a
///   pick unmet doesn't drop the face until the next visit.
///
/// A band or the goal reached in the last 24 hours (rule 1) is delighted
/// already: it keeps its face after the moment, and its line as ever.
PigShown homePig(
  PigState day, {
  required bool night,
  required PigReaction? lastAdd,
  bool nothingToday = false,
  Milestone? milestone,
  ChallengeKind? challengeDone,
  PigMood? hold,
  bool moment = false,
}) {
  // A gentle milestone reached in this visit (feature 31): delighted, its
  // line, by day or night.
  if (milestone != null) return PigShown(PigMood.delighted, milestone.lineKey);
  // A gentle challenge done in this visit (feature 41): the same moment.
  if (challengeDone != null) {
    return PigShown(PigMood.delighted, 'chDone', {'challenge': challengeDone.id});
  }
  final state = pigAtNight(
    pigOnNothingDay(day, marked: nothingToday),
    night: night,
    lastAdd: lastAdd,
  );
  return PigShown(
    moment ? PigMood.delighted : higherFace(state.mood, hold),
    pigBubbleKey(state, lastAdd),
    state.args,
  );
}
