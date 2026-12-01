// Goldens: a row of segments shows its labels at one size (SG1), at 320 dp
// ×2, light: Timeline's All / Spent / Saved and the add sheet's Spent /
// Saved on a phone set to German, where one word is long, and Summary's
// Week / Month in English and in German.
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
  final c = layoutCases.singleWhere((c) => c.takesGolden && c.brightness == Brightness.light);

  Future<void> open(WidgetTester tester, String location, {bool german = false}) async {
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
    await tester.runAsync(app.openJournal);
    await tester.runAsync(
      () => app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 1250,
        currency: german ? 'EUR' : 'USD',
        localDate: '2026-10-01',
        category: SpendCategory.food,
      ),
    );
    await app.pump(tester, location: location);
    await tester.pumpAndSettle();
  }

  testWidgets('SG1 Timeline in German, All / Spent / Saved at one size ($c)', (tester) async {
    await open(tester, '/timeline', german: true);
    await expectLayoutGolden(tester, c, screen: 'timeline', state: 'segments-de', stateId: 'SG1');
  });

  testWidgets('SG1 the add sheet in German, Spent / Saved at one size ($c)', (tester) async {
    await open(tester, '/timeline', german: true);
    await tester.tapId('tl-add');
    await expectLayoutGolden(tester, c, screen: 'add-sheet', state: 'segments-de', stateId: 'SG1');
  });

  testWidgets('SG1 Summary, Week / Month at one size ($c)', (tester) async {
    await open(tester, '/summary');
    await expectLayoutGolden(tester, c, screen: 'summary', state: 'segments', stateId: 'SG1');
  });

  testWidgets('SG1 Summary in German, Week / Month at one size ($c)', (tester) async {
    await open(tester, '/summary', german: true);
    await expectLayoutGolden(tester, c, screen: 'summary', state: 'segments-de', stateId: 'SG1');
  });
}
