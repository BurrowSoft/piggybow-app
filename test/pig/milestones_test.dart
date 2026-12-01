import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/pig/milestones.dart';
import 'package:piggybow/pig/pig_face.dart';
import 'package:piggybow/pig/pig_mood.dart';

/// Feature 31, gentle milestones, as a rule: the 10th, 50th, 100th, 250th
/// and 500th of the person's own entries, the first save and a month since
/// the first entry, each celebrated once; the one Home shows next waits
/// until it does, however it was reached.
void main() {
  final day = DateTime(2026, 10, 2);

  /// [n] entries added on [on] (the first [saves] of them saves).
  List<MilestoneEntry> notes(int n, {int saves = 0, DateTime? on}) => [
    for (var i = 1; i <= n; i++)
      MilestoneEntry(id: 'e$i', saved: i <= saves, addedOn: on ?? day),
  ];

  group('what is reached', () {
    test('the counts', () {
      expect(milestonesReached(notes(9), day), isEmpty);
      expect(milestonesReached(notes(10), day), {Milestone.notes10});
      expect(milestonesReached(notes(49), day), {Milestone.notes10});
      expect(milestonesReached(notes(100), day), {
        Milestone.notes10,
        Milestone.notes50,
        Milestone.notes100,
      });
      expect(milestonesReached(notes(500), day), {
        Milestone.notes10,
        Milestone.notes50,
        Milestone.notes100,
        Milestone.notes250,
        Milestone.notes500,
      });
    });

    test('the first save', () {
      expect(milestonesReached(notes(1, saves: 1), day), {Milestone.firstSave});
      expect(milestonesReached(notes(3), day), isEmpty);
    });

    test('a month since the day the first entry was added', () {
      final first = notes(1, on: DateTime(2026, 9, 2));
      expect(milestonesReached(first, DateTime(2026, 10, 1)), isEmpty);
      expect(milestonesReached(first, DateTime(2026, 10, 2)), {Milestone.oneMonth});
      expect(milestonesReached(first, DateTime(2026, 12, 25)), {Milestone.oneMonth});
      // The earliest entry counts, whatever the order.
      final both = [
        MilestoneEntry(id: 'b', saved: false, addedOn: DateTime(2026, 9, 20)),
        MilestoneEntry(id: 'a', saved: false, addedOn: DateTime(2026, 9, 2)),
      ];
      expect(milestonesReached(both, day), {Milestone.oneMonth});
    });

    test("a month from 31 January is February's last day", () {
      final first = notes(1, on: DateTime(2027, 1, 31));
      expect(milestonesReached(first, DateTime(2027, 2, 27)), isEmpty);
      expect(milestonesReached(first, DateTime(2027, 2, 28)), {Milestone.oneMonth});
    });

    test('no entries: nothing, never a month', () {
      expect(milestonesReached(const [], day), isEmpty);
    });
  });

  group('the one Home shows next', () {
    test('a milestone reached and not celebrated waits, however it came', () {
      expect(dueMilestone({Milestone.notes10}, const {}), Milestone.notes10);
      expect(dueMilestone({Milestone.notes10}, {Milestone.notes10}), isNull);
      expect(dueMilestone(const {}, const {}), isNull);
    });

    test('never twice: a celebrated one stays so, even reached again', () {
      // 10 notes, one deleted, a 10th again: still celebrated.
      final celebrated = {Milestone.notes10};
      expect(dueMilestone(milestonesReached(notes(10), day), celebrated), isNull);
    });

    test('several waiting: the highest count first, then the first save, '
        'then the month, one at a time', () {
      final reached = milestonesReached(
        notes(50, saves: 1, on: DateTime(2026, 8, 1)),
        day,
      );
      final celebrated = <Milestone>{};
      final order = <Milestone>[];
      for (var m = dueMilestone(reached, celebrated);
          m != null;
          m = dueMilestone(reached, celebrated)) {
        order.add(m);
        celebrated.add(m);
      }
      expect(order, [
        Milestone.notes50,
        Milestone.notes10,
        Milestone.firstSave,
        Milestone.oneMonth,
      ]);
    });

    test("one no longer reached (entries deleted) doesn't wait", () {
      expect(dueMilestone(milestonesReached(notes(9), day), const {}), isNull);
    });
  });

  test('ids and lines: one each, stable', () {
    expect({for (final m in Milestone.values) m.id}, hasLength(7));
    expect({for (final m in Milestone.values) m.lineKey}, hasLength(7));
    for (final m in Milestone.values) {
      expect(Milestone.fromId(m.id), m);
    }
    expect(Milestone.fromId('notes_7'), isNull);
  });

  test('on Home: delighted with its line, over the night pig and a reaction', () {
    const calm = PigState(PigMood.calm, 'pigCalm1');
    expect(
      homePig(calm, night: true, lastAdd: PigReaction.spend, milestone: Milestone.notes100),
      const PigShown(PigMood.delighted, 'pigMilestone100'),
    );
    expect(
      homePig(calm, night: false, lastAdd: null, milestone: Milestone.oneMonth),
      const PigShown(PigMood.delighted, 'pigMilestoneMonth'),
    );
  });
}
