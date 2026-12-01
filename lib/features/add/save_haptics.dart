import 'package:flutter/services.dart';

import '../../goal/goal_progress.dart' show goalBandCount;
import '../../journal/entry.dart';
import '../../journal/goal.dart';
import '../../journal/journal_store.dart';

/// Feature 34: a save, felt. A light tap once an entry is added or an edit
/// saved; a medium one when that save colored in a band of its goal's
/// rainbow, or reached the goal ([goalsBefore]: every goal as it stood
/// before the save). HapticFeedback follows the phone's own touch-feedback
/// setting, so the app has no setting of its own.
Future<void> feelSaved(
  JournalStore store,
  Entry saved, {
  required Map<String, Goal> goalsBefore,
}) async {
  final goalId = saved.goalId;
  final after = goalId == null ? null : await store.goal(goalId);
  if (newGoalStamp(goalsBefore[goalId], after)) {
    await HapticFeedback.mediumImpact();
  } else {
    await HapticFeedback.lightImpact();
  }
}

/// Whether [after] has a stamp [before] didn't: a band of its rainbow
/// colored in, or the goal reached, for the first time (the stamps are
/// sticky, so a band filled again after money was taken out has none new).
bool newGoalStamp(Goal? before, Goal? after) {
  if (before == null || after == null) return false;
  if (before.reachedAt == null && after.reachedAt != null) return true;
  for (var i = 0; i < goalBandCount; i++) {
    if (before.bandReachedAt[i] == null && after.bandReachedAt[i] != null) {
      return true;
    }
  }
  return false;
}
