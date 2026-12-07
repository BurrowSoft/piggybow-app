import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/money/money.dart';

/// [amountZeroOrLess]: what a plan's field answers with "Enter a plan above
/// 0.": 0 in any form the parser reads, or a minus sign in front (ASCII, or
/// the typographic one some keyboards type); never an amount, nothing, or
/// other text the parser can't read.
void main() {
  final minus = String.fromCharCode(0x2212);

  test('0, and a minus sign in front: 0 or less', () {
    for (final typed in ['0', '0.00', ' 0 ', '00', '-506', ' -1', '-0', '-', '${minus}506', '-abc']) {
      expect(amountZeroOrLess(typed, 'USD'), isTrue, reason: '"$typed"');
    }
    expect(amountZeroOrLess('0', 'JPY'), isTrue);
  });

  test('an amount, nothing, or other text: not 0 or less', () {
    for (final typed in ['506', '0.5', '.01', '', '   ', '1.2.3', 'abc', '5-']) {
      expect(amountZeroOrLess(typed, 'USD'), isFalse, reason: '"$typed"');
    }
  });
}
