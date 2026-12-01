// Goldens: a Timeline spend names its category once (TC1), at 360 dp ×1 and
// 320 dp ×2, light and dark: one with no note and no feeling (one line),
// one with no note and a feeling (the feeling alone under the category),
// and one with a note ("category · feeling" under it, as before). Then the
// same three rows on a phone set to German, at 320 dp ×2, light.
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

void main() {
  setUpAll(loadAppFonts);

  Future<void> open(WidgetTester tester, LayoutCase c, {bool german = false}) async {
    setLayout(tester, c);
    // German: a phone set to German, in Germany, in euros.
    final app =
        (german
              ? TestApp(
                  shippedLocales: AppConfig.shippedLanguages,
                  deviceLanguage: 'de',
                  deviceCountry: 'DE',
                  deviceLocaleName: 'de_DE',
                  currency: 'EUR',
                )
              : TestApp(currency: 'USD'))
          ..prefs.appearance = c.appearance;
    final currency = german ? 'EUR' : 'USD';
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() async {
      for (final (minor, category, feeling, note) in [
        (1250, SpendCategory.food, null, ''),
        (320, SpendCategory.transport, Feeling.worthIt, ''),
        (4500, SpendCategory.fun, Feeling.notSure, 'Concert with Mai'),
      ]) {
        await app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: minor,
          currency: currency,
          localDate: '2026-10-02',
          category: category,
          feeling: feeling,
          note: note,
        );
      }
    });
    await app.pump(tester);
    await tester.tapId('tab-timeline');
    await tester.pumpAndSettle();
  }

  bool shot(LayoutCase c) => c.takesGolden || (c.width == 360 && c.textScale == 1);

  for (final c in layoutCases.where(shot)) {
    testWidgets('TC1 the category once ($c)', (tester) async {
      await open(tester, c);
      await expectLayoutGolden(tester, c, screen: 'timeline', state: 'category-once', stateId: 'TC1');
    });
  }

  final de = layoutCases.singleWhere((c) => c.takesGolden && c.brightness == Brightness.light);
  testWidgets('TC1 the category once, in German ($de)', (tester) async {
    await open(tester, de, german: true);
    await expectLayoutGolden(tester, de, screen: 'timeline', state: 'category-once-de', stateId: 'TC1');
  });
}
