import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/pig/milestones.dart';
import 'package:piggybow/pig/pig_face.dart';
import 'package:piggybow/pig/pig_mood.dart';

/// Feature 31, gentle milestones, as a rule: the 10th, 50th, 100th, 250th
/// and 500th of the person's own entries, the first save and a month since
/// the first entry, each celebrated once; what passed before they were ever
/// checked passes quietly.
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

  group('after an Add', () {
    test('the Add that makes 10 shows the 10th note, once', () {
      final first = checkMilestones(
        own: notes(10),
        celebrated: const {},
        today: day,
        added: 'e10',
      );
      expect(first.show, Milestone.notes10);
      expect(first.celebrated, {Milestone.notes10});
      // The 11th: nothing more.
      final next = checkMilestones(
        own: notes(11),
        celebrated: first.celebrated,
        today: day,
        added: 'e11',
      );
      expect(next.show, isNull);
      // Deleted back to 9, then a 10th again: never twice.
      final again = checkMilestones(
        own: notes(10),
        celebrated: next.celebrated,
        today: day,
        added: 'e10',
      );
      expect(again.show, isNull);
    });

    test('the first save shows; a second save does not', () {
      final first = checkMilestones(
        own: notes(3, saves: 1).reversed.toList(),
        celebrated: const {},
        today: day,
        added: 'e1',
      );
      expect(first.show, Milestone.firstSave);
      final second = checkMilestones(
        own: notes(4, saves: 2),
        celebrated: first.celebrated,
        today: day,
        added: 'e2',
      );
      expect(second.show, isNull);
    });

    test('one Add, two milestones: the count shows, both are celebrated', () {
      final both = checkMilestones(
        own: [
          ...notes(9),
          MilestoneEntry(id: 's', saved: true, addedOn: day),
        ],
        celebrated: const {},
        today: day,
        added: 's',
      );
      expect(both.show, Milestone.notes10);
      expect(both.celebrated, {Milestone.notes10, Milestone.firstSave});
    });

    test('reached some other way (Add again, money taken out): marked '
        'quietly at the next Add', () {
      final quiet = checkMilestones(
        own: notes(11),
        celebrated: const {},
        today: day,
        added: 'e11',
      );
      expect(quiet.show, isNull);
      expect(quiet.celebrated, {Milestone.notes10});
    });

    test('never checked before (a journal from before milestones): what was '
        'there passes quietly, what this Add reaches shows', () {
      final upgrade = checkMilestones(
        own: notes(50, saves: 3, on: DateTime(2026, 6, 1)),
        celebrated: null,
        today: day,
        added: 'e50',
      );
      expect(upgrade.show, Milestone.notes50);
      expect(upgrade.celebrated, {
        Milestone.notes10,
        Milestone.notes50,
        Milestone.firstSave,
        Milestone.oneMonth,
      });
    });

    test("the month is Home's read's to show, never an Add's", () {
      final add = checkMilestones(
        own: notes(3, on: DateTime(2026, 8, 1)),
        celebrated: const {},
        today: day,
        added: 'e3',
      );
      expect(add.show, isNull);
      expect(add.celebrated, isEmpty, reason: 'left for the read');
    });
  });

  group("at Home's read", () {
    test('a month since the first entry shows, once', () {
      final read = checkMilestones(
        own: notes(3, on: DateTime(2026, 9, 1)),
        celebrated: const {},
        today: day,
      );
      expect(read.show, Milestone.oneMonth);
      expect(read.celebrated, {Milestone.oneMonth});
      final later = checkMilestones(
        own: notes(3, on: DateTime(2026, 9, 1)),
        celebrated: read.celebrated,
        today: day,
      );
      expect(later.show, isNull);
    });

    test('the first check of a journal (or of one restored from a backup '
        'from before milestones): everything reached passes quietly', () {
      final first = checkMilestones(
        own: notes(120, saves: 1, on: DateTime(2026, 5, 1)),
        celebrated: null,
        today: day,
      );
      expect(first.show, isNull);
      expect(first.celebrated, {
        Milestone.notes10,
        Milestone.notes50,
        Milestone.notes100,
        Milestone.firstSave,
        Milestone.oneMonth,
      });
    });

    test('a count never shows at a read', () {
      final read = checkMilestones(
        own: notes(10),
        celebrated: const {},
        today: day,
      );
      expect(read.show, isNull);
      expect(read.celebrated, isEmpty, reason: "an Add's to show");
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
