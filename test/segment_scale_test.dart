import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';

import 'helpers.dart';

/// A row of segments shows its labels at one size: when one label must
/// shrink to stay whole on its line, the others shrink with it, never more
/// than it. Timeline's All / Spent / Saved, the add sheet's Spent / Saved
/// and Summary's Week / Month, in every language the app ships, at 320 dp
/// with text ×2.
void main() {
  const countries = {'en': 'US', 'de': 'DE', 'pt': 'BR', 'es': 'ES', 'fr': 'FR'};

  Future<void> open(WidgetTester tester, String language, String location) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(320 * 3, 780 * 3);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final country = countries[language]!;
    final app = TestApp(
      shippedLocales: AppConfig.shippedLanguages,
      deviceLanguage: language,
      deviceCountry: country,
      deviceLocaleName: '${language}_$country',
      currency: 'EUR',
    );
    await tester.runAsync(app.openJournal);
    await tester.runAsync(
      () => app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 1250,
        currency: 'EUR',
        localDate: '2026-10-01',
        category: SpendCategory.food,
      ),
    );
    await app.pump(tester, location: location);
    await tester.pumpAndSettle();
  }

  /// How tall each segment's label is drawn (its scale, at one font).
  Map<String, double> drawn(WidgetTester tester, List<String> ids) => {
    for (final id in ids)
      id: tester.getRect(find.descendant(of: byId(id), matching: find.byType(Text)).first).height,
  };

  /// Logs the row's shared scale (drawn height over laid-out height), as
  /// "segment scale:" lines, for the look of each language.
  void logScale(WidgetTester tester, String language, String what, List<String> ids) {
    final scales = [
      for (final id in ids)
        () {
          final text = find.descendant(of: byId(id), matching: find.byType(Text)).first;
          return tester.getRect(text).height / tester.renderObject<RenderBox>(text).size.height;
        }(),
    ];
    final smallest = scales.reduce((a, b) => a < b ? a : b);
    debugPrint('segment scale: $language | $what | ${smallest.toStringAsFixed(3)}');
  }

  void expectOneSize(Map<String, double> heights, String what) {
    final smallest = heights.values.reduce((a, b) => a < b ? a : b);
    for (final e in heights.entries) {
      expect(e.value, closeTo(smallest, 0.5), reason: '$what: ${e.key} at ${e.value} dp, the smallest at $smallest ($heights)');
    }
  }

  for (final language in AppConfig.shippedLanguages) {
    testWidgets("$language: Timeline's All / Spent / Saved at one size", (tester) async {
      await open(tester, language, '/timeline');
      const ids = ['tl-filter-all', 'tl-filter-spent', 'tl-filter-saved'];
      logScale(tester, language, 'Timeline', ids);
      expectOneSize(drawn(tester, ids), 'Timeline');
    });

    testWidgets("$language: the add sheet's Spent / Saved at one size", (tester) async {
      await open(tester, language, '/timeline');
      await tester.tapId('tl-add');
      const ids = ['add-seg-spent', 'add-seg-saved'];
      logScale(tester, language, 'the add sheet', ids);
      expectOneSize(drawn(tester, ids), 'the add sheet');
    });

    testWidgets("$language: Summary's Week / Month at one size", (tester) async {
      await open(tester, language, '/summary');
      const ids = ['sum-week', 'sum-month'];
      logScale(tester, language, 'Summary', ids);
      expectOneSize(drawn(tester, ids), 'Summary');
    });
  }
}
