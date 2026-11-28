import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/pig/pig_face.dart';
import 'package:piggybow/pig/pig_mood.dart';

/// Feature 7, the pig's face after a spend, as a rule: delighted for the
/// moment after "Worth it" onto Home, then the week's face; never lower than
/// the face shown just before the visit's Adds onto Home; the lines as ever.
void main() {
  const happy = PigState(PigMood.happy, 'pigHappyWorth');
  const calm = PigState(PigMood.calm, 'pigCalm2');
  const sleepy = PigState(PigMood.sleepy, 'pigSleepy1');
  const band = PigState(PigMood.delighted, 'pigDelightedBand', {'band': 2});

  test('the moment lasts 3 seconds', () {
    expect(worthMoment, const Duration(seconds: 3));
  });

  group('higherFace', () {
    test('the higher of the two, sleepy lowest', () {
      expect(higherFace(PigMood.calm, PigMood.happy), PigMood.happy);
      expect(higherFace(PigMood.happy, PigMood.calm), PigMood.happy);
      expect(higherFace(PigMood.sleepy, PigMood.delighted), PigMood.delighted);
      expect(higherFace(PigMood.calm, PigMood.calm), PigMood.calm);
    });

    test('no floor: the face itself', () {
      for (final m in PigMood.values) {
        expect(higherFace(m, null), m, reason: m.name);
      }
    });
  });

  group('homePig', () {
    test('nothing added: the state, face and line', () {
      expect(
        homePig(happy, night: false, lastAdd: null),
        const PigShown(PigMood.happy, 'pigHappyWorth'),
      );
    });

    test('the moment after "Worth it": delighted, with the reaction line', () {
      expect(
        homePig(calm, night: false, lastAdd: PigReaction.worth, moment: true),
        const PigShown(PigMood.delighted, 'pigAfterWorth'),
      );
    });

    test("after the moment: the week's face, in one swap", () {
      expect(
        homePig(calm, night: false, lastAdd: PigReaction.worth).face,
        PigMood.calm,
      );
    });

    test('the hold: never lower than the face shown before the Add', () {
      // A "Not really" spend that leaves the worth pick unmet: the week is
      // calm now, the pig showed happy just before.
      expect(
        homePig(
          calm,
          night: false,
          lastAdd: PigReaction.notReally,
          hold: PigMood.happy,
        ),
        const PigShown(PigMood.happy, 'pigAfterNotReally'),
        reason: 'the face holds; the line is the reaction, as ever',
      );
    });

    test('the hold is only a floor: a face above it shows', () {
      expect(
        homePig(happy, night: false, lastAdd: PigReaction.save, hold: PigMood.calm)
            .face,
        PigMood.happy,
      );
      expect(
        homePig(sleepy, night: false, lastAdd: PigReaction.spend, hold: PigMood.sleepy)
            .face,
        PigMood.sleepy,
      );
    });

    test('a band reached in the last 24 h keeps its delighted face after the '
        'moment, and its line as ever', () {
      expect(
        homePig(band, night: false, lastAdd: PigReaction.worth, moment: true),
        const PigShown(PigMood.delighted, 'pigAfterWorth', {'band': 2}),
      );
      expect(
        homePig(band, night: false, lastAdd: PigReaction.worth).face,
        PigMood.delighted,
      );
      expect(
        homePig(band, night: false, lastAdd: PigReaction.save),
        const PigShown(PigMood.delighted, 'pigDelightedBand', {'band': 2}),
        reason: 'after a save, the band line (§4.7)',
      );
    });

    group('at night', () {
      test('nothing added: the night pig', () {
        expect(
          homePig(happy, night: true, lastAdd: null),
          const PigShown(PigMood.sleepy, 'homeNightLine'),
        );
      });

      test('the moment: delighted', () {
        expect(
          homePig(happy, night: true, lastAdd: PigReaction.worth, moment: true)
              .face,
          PigMood.delighted,
        );
      });

      test("after the moment: the week's face, never the night pig", () {
        expect(
          homePig(happy, night: true, lastAdd: PigReaction.worth),
          const PigShown(PigMood.happy, 'pigAfterWorth'),
        );
      });

      test('the face shown before the first Add of a night is the night pig: '
          'it holds nothing up', () {
        final before = homePig(happy, night: true, lastAdd: null).face;
        expect(before, PigMood.sleepy);
        expect(
          homePig(calm, night: true, lastAdd: PigReaction.notReally, hold: before)
              .face,
          PigMood.calm,
        );
      });
    });

    test('each reaction keeps its own line', () {
      for (final r in PigReaction.values) {
        expect(
          homePig(calm, night: false, lastAdd: r, hold: PigMood.happy).lineKey,
          pigBubbleKey(calm, r),
          reason: r.name,
        );
      }
    });
  });
}
