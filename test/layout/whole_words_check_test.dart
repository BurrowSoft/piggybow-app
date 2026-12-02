import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/chip_label.dart';

import 'layout_matrix.dart';

/// The layout check's own controls: a word or an amount split across lines
/// fails it, and so does a faded or ellipsized text; text broken only
/// between words, and a chip label wrapped in whole words, pass.
void main() {
  test('a break inside an amount counts as a broken word', () {
    expect(splitsAWord('9', ','), isTrue, reason: '"\$9" | ",999"');
    expect(splitsAWord('\$', '9'), isTrue);
    expect(splitsAWord('.', '9'), isTrue);
    expect(splitsAWord('o', 'r'), isTrue);
    expect(splitsAWord(' ', '\$'), isFalse);
    expect(splitsAWord(',', ' '), isFalse);
    expect(splitsAWord(':', ' '), isFalse);
  });

  Future<void> pumpText(WidgetTester tester, String text, double width) =>
      tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: width,
              child: Text(text, style: const TextStyle(fontSize: 20)),
            ),
          ),
        ),
      );

  testWidgets('an amount wider than its line fails the check', (tester) async {
    await pumpText(tester, '\$9,999,999,999.99', 60);
    expect(
      () => expectWholeWords(tester, reason: 'control'),
      throwsA(isA<TestFailure>()),
    );
  });

  testWidgets('text broken only between words passes', (tester) async {
    await pumpText(tester, 'Every bit of it was you', 120);
    expectWholeWords(tester, reason: 'control');
  });

  /// [text]'s own width at the controls' size.
  double widthOf(String text) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: const TextStyle(fontSize: 20)),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  // The check reads the line breaks the screen made, at the width it made
  // them, with no slack: a word that breaks by a fraction of a pixel is
  // still broken.
  testWidgets('a number broken by under half a pixel fails the check', (
    tester,
  ) async {
    // "26" in a box 0.3 px narrower than itself: "2" over "6" on screen.
    await pumpText(tester, '26', widthOf('26') - 0.3);
    expect(
      () => expectWholeWords(tester, reason: 'control'),
      throwsA(
        isA<TestFailure>().having(
          (e) => e.message,
          'message',
          contains('a word broken after "2"'),
        ),
      ),
    );
  });

  testWidgets('one line clipped by under half a pixel fails the check', (
    tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: widthOf('Worth') - 0.3,
            child: const Text(
              'Worth',
              softWrap: false,
              style: TextStyle(fontSize: 20),
            ),
          ),
        ),
      ),
    );
    expect(
      () => expectWholeWords(tester, reason: 'control'),
      throwsA(
        isA<TestFailure>().having((e) => e.message, 'message', contains('cut off')),
      ),
    );
  });

  testWidgets('text exactly as wide as its box passes', (tester) async {
    await pumpText(tester, '26', widthOf('26'));
    expectWholeWords(tester, reason: 'control');
  });

  // Its box is its longest line, narrower than the width its lines were
  // broken at: laid out again at that box, it would gain breaks it never
  // had on screen.
  testWidgets('a centred text as wide as its longest line passes', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 130,
            child: Center(
              child: Text(
                'Every bit of it was you',
                textAlign: TextAlign.center,
                textWidthBasis: TextWidthBasis.longestLine,
                style: TextStyle(fontSize: 20),
              ),
            ),
          ),
        ),
      ),
    );
    expectWholeWords(tester, reason: 'control');
  });

  // A faded or cut text fails, and the chips' own label passes.
  Future<void> pumpChip(WidgetTester tester, Widget Function(double) label) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 160,
                child: ChipWrap(
                  chips: (rowWidth) => [
                    ChoiceChip(
                      label: label(rowWidth),
                      selected: false,
                      onSelected: (_) {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  testWidgets("a chip's own label, faded at its edge, fails the check", (
    tester,
  ) async {
    await pumpChip(tester, (_) => const Text('Hat sich gelohnt, sehr'));
    expect(
      () => expectWholeWords(tester, reason: 'control'),
      throwsA(isA<TestFailure>()),
    );
  });

  testWidgets('the same words as a ChipLabel wrap whole, and pass', (
    tester,
  ) async {
    await pumpChip(
      tester,
      (rowWidth) => ChipLabel('Hat sich gelohnt, sehr', rowWidth: rowWidth),
    );
    expect(tester.takeException(), isNull, reason: 'no overflow');
    expectWholeWords(tester, reason: 'control');
  });

  testWidgets('an ellipsized line fails the check', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 80,
            child: Text(
              'Every bit of it was you',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );
    expect(
      () => expectWholeWords(tester, reason: 'control'),
      throwsA(isA<TestFailure>()),
    );
  });
}
