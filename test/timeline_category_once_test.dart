import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/semantics_id.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/money/money.dart';

import 'helpers.dart';

/// A Timeline spend names its category once. With no note, the category is
/// the title, and the feeling, if one is set, is the only line under it
/// (with none, the row is one line). With a note, the note is the title and
/// "category · feeling" the line under it, as before. A screen reader hears
/// the category, the feeling and the amount once each.
void main() {
  // Tests run on Friday 2 October 2026, 08:30 in Bangkok (helpers.dart).
  String money(int minor) => formatMoney(minor, 'THB', 'en_US');

  Future<void> open(WidgetTester tester, {String note = '', Feeling? feeling}) async {
    final app = TestApp();
    await tester.runAsync(app.openJournal);
    await tester.runAsync(
      () => app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 12050,
        currency: 'THB',
        localDate: '2026-10-02',
        category: SpendCategory.food,
        feeling: feeling,
        note: note,
      ),
    );
    await app.pump(tester);
    await tester.tapId('tab-timeline');
    tester.expectScreen('timeline-screen');
    await tester.pumpAndSettle();
  }

  Finder row() => find.byWidgetPredicate((w) => w is TestId && w.id.startsWith('tl-row-'));

  /// The row's texts, top to bottom: title, the line under it if any, amount.
  List<String> rowTexts(WidgetTester tester) => [
    for (final t in tester.widgetList<Text>(find.descendant(of: row(), matching: find.byType(Text))))
      t.data ?? t.textSpan!.toPlainText(),
  ];

  /// What a screen reader hears for the row (its one merged node).
  String heard(WidgetTester tester) =>
      tester.getSemantics(find.bySemanticsIdentifier(RegExp('^tl-row-'))).getSemanticsData().label;

  testWidgets('no note, no feeling: the category alone, on one line', (tester) async {
    await open(tester);
    expect(rowTexts(tester), ['Food & drinks', money(12050)]);
  });

  for (final (feeling, label) in [
    (Feeling.worthIt, 'Worth it'),
    (Feeling.notSure, 'Not sure'),
    (Feeling.notReally, 'Not really'),
  ]) {
    testWidgets('no note, "$label": the category, then the feeling alone', (tester) async {
      await open(tester, feeling: feeling);
      expect(rowTexts(tester), ['Food & drinks', label, money(12050)]);
    });
  }

  testWidgets('a note: the note, then "category · feeling", as before', (tester) async {
    await open(tester, note: 'Khao soi', feeling: Feeling.worthIt);
    expect(rowTexts(tester), ['Khao soi', 'Food & drinks · Worth it', money(12050)]);
  });

  testWidgets('a note and no feeling: the note, then the category', (tester) async {
    await open(tester, note: 'Khao soi');
    expect(rowTexts(tester), ['Khao soi', 'Food & drinks', money(12050)]);
  });

  testWidgets('a screen reader hears the category, the feeling and the amount once each', (
    tester,
  ) async {
    await open(tester, feeling: Feeling.notSure);
    final label = heard(tester);
    expect(label, contains(money(12050)), reason: 'the row is read out at all');
    for (final part in ['Food & drinks', 'Not sure', money(12050)]) {
      expect(part.allMatches(label), hasLength(1), reason: '"$part" in "$label"');
    }
  });
}
