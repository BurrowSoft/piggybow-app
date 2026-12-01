// Feature 28, round-up saves: after a spend, the difference up to the next
// round amount, offered as a save toward the goal a save goes to by default
// (Me → Money → Round-up saves). Integers only, in the home currency.
//
// The step: a whole unit for a currency with decimals (4.40 → 5.00); for one
// without, the next 100 (JPY 437 → 500), or the next 1,000 for KRW, VND,
// IDR, IRR and UGX. Nothing is offered when the amount is already round.

import 'package:flutter/foundation.dart' show immutable;

import '../journal/entry.dart';
import '../journal/goal.dart';
import '../money/currency.dart' show minorDigitsOf;

/// The currencies without decimals whose everyday amounts run in thousands:
/// a round-up goes to their next 1,000, not their next 100.
const roundUpThousands = {'KRW', 'VND', 'IDR', 'IRR', 'UGX'};

/// The round amount a spend in [currency] rounds up to, in minor units, for
/// a currency with [minorDigits] decimals: one whole unit when it has any
/// (100 minor units with two, 1,000 with three); without, 100, or 1,000 for
/// [roundUpThousands].
int roundUpStep(String currency, int minorDigits) {
  if (minorDigits < 0) {
    throw ArgumentError.value(
      minorDigits,
      'minorDigits',
      'must not be negative',
    );
  }
  if (minorDigits == 0) return roundUpThousands.contains(currency) ? 1000 : 100;
  var step = 1;
  for (var i = 0; i < minorDigits; i++) {
    step *= 10;
  }
  return step;
}

/// What takes [minor] units of [currency] up to its next [roundUpStep]: 0
/// when [minor] is already round, and then nothing is offered. Throws for a
/// negative amount, or a currency this build doesn't list.
int roundUpMinor(int minor, String currency) {
  if (minor < 0) {
    throw ArgumentError.value(minor, 'minor', 'must not be negative');
  }
  final step = roundUpStep(currency, minorDigitsOf(currency));
  final rest = minor % step;
  return rest == 0 ? 0 : step - rest;
}

/// A round-up offered after a spend: [amountMinor] of the home [currency],
/// to save toward [goal].
@immutable
class RoundUpOffer {
  const RoundUpOffer({
    required this.goal,
    required this.amountMinor,
    required this.currency,
  });

  /// The goal a save goes to by default (JournalStore.activeGoal): with
  /// several (Plus), the one last saved to, else the oldest.
  final Goal goal;

  /// Above 0, and less than one [roundUpStep].
  final int amountMinor;

  /// The journal's home currency.
  final String currency;
}

/// The round-up to offer after [added] was added, or null. Only with Me →
/// Round-up saves [on]; after a spend the person added (never one a repeat
/// added); with [goal], the goal a save goes to by default, active; and
/// only when the round-up is above 0. It's in the [home] currency: a spend
/// in another currency rounds up its home amount.
RoundUpOffer? roundUpOffer({
  required bool on,
  required Entry added,
  required String? home,
  required Goal? goal,
}) {
  if (!on || home == null || goal == null) return null;
  if (goal.status != GoalStatus.active) return null;
  if (added.type != EntryType.spent || added.auto) return null;
  // Its amount at home: in another currency, the one it was converted to.
  if (added.currency != home && added.convertedMinor == null) return null;
  final minor = roundUpMinor(added.homeMinor, home);
  if (minor == 0) return null;
  return RoundUpOffer(goal: goal, amountMinor: minor, currency: home);
}
