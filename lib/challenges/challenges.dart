import 'package:flutter/foundation.dart';

import '../core/clock.dart';
import '../journal/entry.dart';
import '../wants/want.dart';

/// Gentle challenges (feature 41): opt-in, one at a time. Every step is
/// something the person did in the app; nothing counts what they didn't
/// do (an empty day is never a "no-spend day"). Progress never goes back,
/// nothing fails, and it's always worked out from the journal, never
/// stored.
enum ChallengeKind {
  /// A Saturday and the Sunday after it, both marked "Nothing today", with
  /// no spend on them: 2 days.
  noSpendWeekend('no_spend_weekend', 2),

  /// Weeks (Monday to Sunday) with a save, a repeat's too, in a row or not:
  /// 4 weeks.
  saveWeekly('save_weekly', 4),

  /// Days with an entry the person noted, or marked "Nothing today", in a
  /// row or not: 7 days.
  noteSevenDays('note_seven_days', 7),

  /// Wants put on the wait list since it started and answered on or after
  /// their day, whichever the answer: 3 wants.
  waitWants('wait_wants', 3);

  const ChallengeKind(this.id, this.target);

  /// The stored value.
  final String id;

  /// The steps that finish it.
  final int target;

  static ChallengeKind? fromId(Object? id) =>
      values.where((k) => k.id == id).firstOrNull;
}

/// The challenge on, and the day it started (a wire date).
@immutable
class ActiveChallenge {
  const ActiveChallenge(this.kind, this.startedOn);

  final ChallengeKind kind;
  final String startedOn;

  Map<String, Object?> toMap() => {'id': kind.id, 'started_on': startedOn};

  /// Null for anything this build never writes.
  static ActiveChallenge? fromMap(Object? m) {
    if (m is! Map) return null;
    final kind = ChallengeKind.fromId(m['id']);
    final on = m['started_on'];
    if (kind == null || on is! String || parseWireDate(on) == null) {
      return null;
    }
    return ActiveChallenge(kind, on);
  }

  @override
  bool operator ==(Object other) =>
      other is ActiveChallenge &&
      other.kind == kind &&
      other.startedOn == startedOn;

  @override
  int get hashCode => Object.hash(kind, startedOn);
}

/// A challenge done, and the day it was done (a wire date).
@immutable
class DoneChallenge {
  const DoneChallenge(this.kind, this.doneOn);

  final ChallengeKind kind;
  final String doneOn;

  Map<String, Object?> toMap() => {'id': kind.id, 'done_on': doneOn};

  /// Null for anything this build never writes.
  static DoneChallenge? fromMap(Object? m) {
    if (m is! Map) return null;
    final kind = ChallengeKind.fromId(m['id']);
    final on = m['done_on'];
    if (kind == null || on is! String || parseWireDate(on) == null) {
      return null;
    }
    return DoneChallenge(kind, on);
  }

  @override
  bool operator ==(Object other) =>
      other is DoneChallenge && other.kind == kind && other.doneOn == doneOn;

  @override
  int get hashCode => Object.hash(kind, doneOn);
}

/// What a challenge counts from: the entries, the days marked "Nothing
/// today", and the wait list.
class ChallengeFacts {
  const ChallengeFacts({
    required this.entries,
    required this.nothingDays,
    required this.wants,
  });

  final List<Entry> entries;
  final Set<String> nothingDays;
  final List<Want> wants;
}

/// The steps done toward [kind] since [startedOn] (a wire date), at most its
/// target. Only what the person did counts: marks, entries noted, wants
/// waited for.
int challengeSteps(
  ChallengeKind kind, {
  required String startedOn,
  required ChallengeFacts facts,
}) => throw UnimplementedError();
