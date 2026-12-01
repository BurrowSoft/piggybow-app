import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/goal/round_up.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/money/currency.dart';
import 'package:piggybow/money/money.dart' show maxAmountMinor;
import 'package:piggybow/money/rate.dart';

/// Feature 28, the round-up rule: with decimals, up to the next whole unit
/// (4.40 → 5.00); without, up to the next 100 (JPY 437 → 500), or the next
/// 1,000 for KRW, VND, IDR, IRR and UGX; nothing when the amount is already
/// round. Integers only. And when a round-up is offered: Round-up saves on,
/// a spend the person added, a goal to save to, and a round-up above 0, in
/// the home currency.
void main() {
  group('the step', () {
    test('every currency this build lists, each pinned', () {
      const steps = {
        'THB': 100, 'USD': 100, 'EUR': 100, 'GBP': 100, 'JPY': 100, //
        'CNY': 100, 'HKD': 100, 'TWD': 100, 'SGD': 100, 'MYR': 100, //
        'IDR': 1000, 'PHP': 100, 'VND': 1000, 'KRW': 1000, 'INR': 100, //
        'AUD': 100, 'NZD': 100, 'CAD': 100, 'BRL': 100, 'MXN': 100, //
        'ARS': 100, 'CLP': 100, 'COP': 100, 'CHF': 100, 'SEK': 100, //
        'NOK': 100, 'DKK': 100, 'PLN': 100, 'CZK': 100, 'HUF': 100, //
        'TRY': 100, 'ZAR': 100, 'ILS': 100, //
      };
      expect(steps.keys.toSet(), supportedCurrencies.toSet());
      for (final c in supportedCurrencies) {
        expect(roundUpStep(c, minorDigitsOf(c)), steps[c], reason: c);
      }
    });

    test('with decimals, one whole unit: 100 minor units with two, 1,000 '
        'with three', () {
      expect(roundUpStep('USD', 2), 100);
      expect(roundUpStep('KWD', 3), 1000);
      expect(roundUpStep('BHD', 3), 1000);
      // Even a currency of thousands, once it has decimals.
      expect(roundUpStep('KRW', 2), 100);
    });

    test('without decimals: 100, or 1,000 for KRW, VND, IDR, IRR and UGX', () {
      for (final c in ['JPY', 'CLP', 'COP', 'HUF']) {
        expect(roundUpStep(c, 0), 100, reason: c);
      }
      for (final c in ['KRW', 'VND', 'IDR', 'IRR', 'UGX']) {
        expect(roundUpStep(c, 0), 1000, reason: c);
      }
      expect(roundUpThousands, {'KRW', 'VND', 'IDR', 'IRR', 'UGX'});
    });

    test('negative decimals are refused', () {
      expect(() => roundUpStep('USD', -1), throwsArgumentError);
    });
  });

  group('the round-up', () {
    test("the plan's examples", () {
      expect(roundUpMinor(440, 'USD'), 60, reason: '4.40 → 5.00');
      expect(roundUpMinor(437, 'JPY'), 63, reason: '437 → 500');
      expect(roundUpMinor(4300, 'KRW'), 700, reason: '4,300 → 5,000');
    });

    test('more amounts, in and out of each kind', () {
      expect(roundUpMinor(12050, 'THB'), 50);
      expect(roundUpMinor(1, 'EUR'), 99);
      expect(roundUpMinor(199, 'GBP'), 1);
      expect(roundUpMinor(1, 'JPY'), 99);
      expect(roundUpMinor(101, 'HUF'), 99);
      expect(roundUpMinor(25500, 'VND'), 500);
      expect(roundUpMinor(15001, 'IDR'), 999);
      expect(roundUpMinor(999, 'KRW'), 1);
      // The largest amount stored rounds up to a whole one, in integers.
      expect(roundUpMinor(maxAmountMinor, 'USD'), 1);
      expect(roundUpMinor(maxAmountMinor, 'KRW'), 1);
    });

    test('in every currency: a round amount gives nothing; one minor unit '
        'past it, all but one; one short of the next, one', () {
      for (final c in supportedCurrencies) {
        final step = roundUpStep(c, minorDigitsOf(c));
        for (final round in [step, 2 * step, 1000 * step]) {
          expect(roundUpMinor(round, c), 0, reason: '$c $round');
          expect(roundUpMinor(round + 1, c), step - 1, reason: '$c ${round + 1}');
          expect(roundUpMinor(round - 1, c), 1, reason: '$c ${round - 1}');
        }
        expect(roundUpMinor(1, c), step - 1, reason: '$c 1');
      }
    });

    test('0 is round; a negative amount and an unknown currency are refused',
        () {
      expect(roundUpMinor(0, 'USD'), 0);
      expect(() => roundUpMinor(-40, 'USD'), throwsArgumentError);
      expect(() => roundUpMinor(440, 'XYZ'), throwsArgumentError);
    });
  });

  group('the offer', () {
    final t = DateTime.utc(2026, 10, 2, 1, 30);
    final bike = Goal(
      id: 'g1',
      name: 'Bike',
      targetMinor: 1000000,
      createdAt: t,
      updatedAt: t,
    );
    Entry spend(
      int minor, {
      String currency = 'THB',
      int? homeMinor,
      bool auto = false,
      EntryType type = EntryType.spent,
    }) => Entry(
      id: 'e1',
      type: type,
      amountMinor: minor,
      currency: currency,
      category: type == EntryType.spent ? SpendCategory.food : null,
      localDate: '2026-10-02',
      createdAt: t,
      updatedAt: t,
      auto: auto,
      rate: homeMinor == null
          ? null
          : const Rate(units: 3912, scale: 2, direction: RateDirection.toHome),
      convertedMinor: homeMinor,
    );

    RoundUpOffer? offer(Entry added, {bool on = true, Goal? goal}) =>
        roundUpOffer(on: on, added: added, home: 'THB', goal: goal ?? bike);

    test('on, after a spend, with a goal: the round-up toward that goal, in '
        'the home currency', () {
      final o = offer(spend(12040))!;
      expect((o.goal.id, o.amountMinor, o.currency), ('g1', 60, 'THB'));
    });

    test('the switch off: none', () {
      expect(offer(spend(12040), on: false), isNull);
    });

    test('no goal, or one that is no longer active: none', () {
      expect(
        roundUpOffer(on: true, added: spend(12040), home: 'THB', goal: null),
        isNull,
      );
      for (final status in [GoalStatus.reached, GoalStatus.ended]) {
        final g = Goal(
          id: 'g1',
          name: 'Bike',
          targetMinor: 1000000,
          status: status,
          createdAt: t,
          updatedAt: t,
        );
        expect(offer(spend(12040), goal: g), isNull, reason: status.id);
      }
    });

    test('abroad: the home amount rounds up, in the home currency', () {
      // EUR 12.34 at 39.12 is ฿482.74 at home: ฿0.26 to ฿483.00.
      final o = offer(spend(1234, currency: 'EUR', homeMinor: 48274))!;
      expect((o.amountMinor, o.currency), (26, 'THB'));
      // A round amount at home offers nothing, however it was spent.
      expect(offer(spend(1234, currency: 'EUR', homeMinor: 48300)), isNull);
      // In another currency with no home amount, there's nothing to round.
      expect(offer(spend(1234, currency: 'EUR')), isNull);
    });

    test('a round amount: none, since the round-up must be above 0', () {
      expect(offer(spend(12000)), isNull);
    });

    test('a save, money taken out, or an entry a repeat added: none', () {
      expect(offer(spend(12040, type: EntryType.saved)), isNull);
      expect(offer(spend(12040, type: EntryType.withdraw)), isNull);
      expect(offer(spend(12040, auto: true)), isNull);
    });

    test('a home currency not set yet: none', () {
      expect(
        roundUpOffer(on: true, added: spend(12040), home: null, goal: bike),
        isNull,
      );
    });

    test('a home currency without decimals rounds to its own step', () {
      final yen = roundUpOffer(
        on: true,
        added: spend(437, currency: 'JPY'),
        home: 'JPY',
        goal: bike,
      )!;
      expect((yen.amountMinor, yen.currency), (63, 'JPY'));
      final won = roundUpOffer(
        on: true,
        added: spend(4300, currency: 'KRW'),
        home: 'KRW',
        goal: bike,
      )!;
      expect((won.amountMinor, won.currency), (700, 'KRW'));
    });
  });
}
