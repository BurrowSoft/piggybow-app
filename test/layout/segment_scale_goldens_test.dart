// Goldens: a row of choices (SG1), as chips where its pill's labels would
// shrink below 0.75, and as a pill where they don't. At 320 dp ×2, light,
// as chips: Timeline's All / Spent / Saved in Spanish and German, the add
// sheet's Spent / Saved in German, Summary's Week / Month in French. At
// 360 dp ×1, light, in English, the three as pills, as before.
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
  const countries = {'en': 'US', 'de': 'DE', 'es': 'ES', 'fr': 'FR'};
  final chipsCase = layoutCases.singleWhere((c) => c.takesGolden && c.brightness == Brightness.light);
  final pillCase = layoutCases.singleWhere(
    (c) => c.width == 360 && c.textScale == 1 && c.brightness == Brightness.light,
  );

  Future<void> open(WidgetTester tester, LayoutCase c, String language, String location) async {
    setLayout(tester, c);
    final country = countries[language]!;
    final app =
        (language == 'en'
              ? TestApp(currency: 'USD')
              : TestApp(
                  shippedLocales: AppConfig.shippedLanguages,
                  deviceLanguage: language,
                  deviceCountry: country,
                  deviceLocaleName: '${language}_$country',
                  currency: 'EUR',
                ))
          ..prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    await tester.runAsync(
      () => app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 1250,
        currency: language == 'en' ? 'USD' : 'EUR',
        localDate: '2026-10-01',
        category: SpendCategory.food,
      ),
    );
    await app.pump(tester, location: location);
    await tester.pumpAndSettle();
  }

  for (final language in ['es', 'de']) {
    testWidgets('SG1 Timeline as chips, in $language ($chipsCase)', (tester) async {
      await open(tester, chipsCase, language, '/timeline');
      await expectLayoutGolden(tester, chipsCase, screen: 'timeline', state: 'choice-chips-$language', stateId: 'SG1');
    });
  }

  testWidgets('SG1 the add sheet as chips, in German ($chipsCase)', (tester) async {
    await open(tester, chipsCase, 'de', '/timeline');
    await tester.tapId('tl-add');
    await expectLayoutGolden(tester, chipsCase, screen: 'add-sheet', state: 'choice-chips-de', stateId: 'SG1');
  });

  testWidgets('SG1 Summary as chips, in French ($chipsCase)', (tester) async {
    await open(tester, chipsCase, 'fr', '/summary');
    await expectLayoutGolden(tester, chipsCase, screen: 'summary', state: 'choice-chips-fr', stateId: 'SG1');
  });

  testWidgets('SG1 Timeline as a pill ($pillCase)', (tester) async {
    await open(tester, pillCase, 'en', '/timeline');
    await expectLayoutGolden(tester, pillCase, screen: 'timeline', state: 'choice-pill', stateId: 'SG1');
  });

  testWidgets('SG1 the add sheet as a pill ($pillCase)', (tester) async {
    await open(tester, pillCase, 'en', '/timeline');
    await tester.tapId('tl-add');
    await expectLayoutGolden(tester, pillCase, screen: 'add-sheet', state: 'choice-pill', stateId: 'SG1');
  });

  testWidgets('SG1 Summary as a pill ($pillCase)', (tester) async {
    await open(tester, pillCase, 'en', '/summary');
    await expectLayoutGolden(tester, pillCase, screen: 'summary', state: 'choice-pill', stateId: 'SG1');
  });
}
