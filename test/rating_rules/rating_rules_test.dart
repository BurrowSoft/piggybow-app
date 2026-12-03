import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/rating_rules/rating_rules.dart';

/// The rating prompt's rule at its edges, in the phone's own calendar days.
/// Kiritimati is UTC+14 and Pago Pago UTC-11 (neither changes its clocks):
/// a count in UTC days, or in 24-hour spans, lands on the wrong side of the
/// edges below in one zone or the other.
void main() {
  Clock(); // loads the time zone database

  /// The instant [day] starts in [zone], plus [after].
  DateTime startOf(String zone, String day, [Duration after = Duration.zero]) {
    final d = parseWireDate(day)!;
    return Clock.wallClock(d, 0, zone).toUtc().add(after);
  }

  const lastMinute = Duration(hours: 23, minutes: 59);
  const zones = ['Pacific/Kiritimati', 'Pacific/Pago_Pago'];

  test('the days are the phone\'s: the same instant is a different day in '
      'each zone', () {
    final instant = DateTime.utc(2026, 10, 1, 10, 30);
    expect(ratingDay(instant, 'Pacific/Kiritimati'), '2026-10-02');
    expect(ratingDay(instant, 'Pacific/Pago_Pago'), '2026-09-30');
    expect(ratingDay(instant, 'UTC'), '2026-10-01');
  });

  for (final zone in zones) {
    group(zone, () {
      bool may(DateTime nowUtc, {String? firstSeen = '2026-10-02', String? lastAsked}) =>
          mayAskForRating(
            nowUtc: nowUtc,
            zone: zone,
            firstSeen: firstSeen,
            lastAsked: lastAsked,
          );

      test('13 days after first seen: not yet; from the 14th day: yes', () {
        expect(may(startOf(zone, '2026-10-15', lastMinute)), isFalse, reason: 'day 13, its last minute');
        expect(may(startOf(zone, '2026-10-16')), isTrue, reason: 'day 14, its first minute');
        expect(may(startOf(zone, '2026-12-01')), isTrue);
      });

      test('89 days after the last ask: not yet; from the 90th day: yes', () {
        // 2 October + 90 days = 31 December.
        expect(
          may(startOf(zone, '2026-12-30', lastMinute), firstSeen: '2026-01-01', lastAsked: '2026-10-02'),
          isFalse,
          reason: 'day 89, its last minute',
        );
        expect(
          may(startOf(zone, '2026-12-31'), firstSeen: '2026-01-01', lastAsked: '2026-10-02'),
          isTrue,
          reason: 'day 90, its first minute',
        );
      });

      test('both rules hold: old enough but asked lately, or never asked but '
          'too new, asks nothing', () {
        expect(
          may(startOf(zone, '2026-11-01'), firstSeen: '2026-01-01', lastAsked: '2026-10-02'),
          isFalse,
        );
        expect(may(startOf(zone, '2026-10-10')), isFalse);
      });
    });
  }

  test('no first seen, or one that can\'t be read: never', () {
    final later = DateTime.utc(2030, 1, 1);
    expect(mayAskForRating(nowUtc: later, zone: 'UTC', firstSeen: null, lastAsked: null), isFalse);
    expect(mayAskForRating(nowUtc: later, zone: 'UTC', firstSeen: '2026-02-30', lastAsked: null), isFalse);
  });

  test('the limits, as named', () {
    expect((ratingMinAgeDays, ratingGapDays, ratingNotedDay), (14, 90, 30));
  });
}
