import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/adaptive_choice.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';

import 'helpers.dart';
import 'helpers/fonts.dart';
import 'layout/layout_matrix.dart' show expectWholeWords;

/// Timeline's All / Spent / Saved, the add sheet's Spent / Saved and
/// Summary's Week / Month are a pill of segments while its labels fit at
/// 0.75 of their size or more (all at one size), and below that the same
/// choices as chips at full size, wrapping onto more lines. Decided by
/// measuring, per row: every language at 320 and 360 dp, text ×1, ×1.3 and
/// ×2, against the scale the pill really draws at (read with the pill
/// forced), in the app's own fonts. The same ids, selection and semantics
/// either way.
void main() {
  // The test font draws every letter 1 em wide, far wider than the app's:
  // the forms below are the app's only in its own fonts.
  setUpAll(loadAppFonts);
  const countries = {'en': 'US', 'de': 'DE', 'pt': 'BR', 'es': 'ES', 'fr': 'FR'};
  const rows = {
    'Timeline': ['tl-filter-all', 'tl-filter-spent', 'tl-filter-saved'],
    'the add sheet': ['add-seg-spent', 'add-seg-saved'],
    'Summary': ['sum-week', 'sum-month'],
  };

  tearDown(() => debugForcePill = false);

  Future<void> open(
    WidgetTester tester,
    String language,
    double width,
    double textScale,
    String location,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = Size(width * 3, 780 * 3);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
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

  /// Opens the screen that shows row [what].
  Future<void> show(WidgetTester tester, String language, double width, double textScale, String what) async {
    await open(tester, language, width, textScale, what == 'Summary' ? '/summary' : '/timeline');
    if (what == 'the add sheet') await tester.tapId('tl-add');
  }

  Finder label(String id) => find.descendant(of: byId(id), matching: find.byType(Text)).first;

  /// The scale a choice's label is drawn at: drawn height over laid-out.
  double scaleOf(WidgetTester tester, String id) =>
      tester.getRect(label(id)).height / tester.renderObject<RenderBox>(label(id)).size.height;

  bool chips(String id) => find.descendant(of: byId(id), matching: find.byType(ChoiceChip)).evaluate().isNotEmpty;

  for (final language in AppConfig.shippedLanguages) {
    for (final width in [320.0, 360.0]) {
      for (final textScale in [1.0, 1.3, 2.0]) {
        final where = '$language ${width.toInt()} dp ×$textScale';
        testWidgets('$where: each row a pill at ≥ 0.75, else chips at full size', (tester) async {
          for (final MapEntry(key: what, value: ids) in rows.entries) {
            // The pill, forced: the scale it draws at, one for the row.
            debugForcePill = true;
            await show(tester, language, width, textScale, what);
            expect(chips(ids.first), isFalse, reason: '$where $what: forced pill');
            final scales = [for (final id in ids) scaleOf(tester, id)];
            final pill = scales.reduce((a, b) => a < b ? a : b);
            for (final s in scales) {
              expect(s, closeTo(pill, 0.01), reason: '$where $what: one size in the pill ($scales)');
            }
            // As it really shows.
            debugForcePill = false;
            await show(tester, language, width, textScale, what);
            final asChips = chips(ids.first);
            debugPrint(
              'choice form: $language | ${width.toInt()}×$textScale | $what | '
              '${pill.toStringAsFixed(3)} | ${asChips ? 'chips' : 'pill'}',
            );
            if (pill >= 0.76) expect(asChips, isFalse, reason: '$where $what: $pill, a pill');
            if (pill <= 0.74) expect(asChips, isTrue, reason: '$where $what: $pill, chips');
            if (asChips) {
              for (final id in ids) {
                expect(chips(id), isTrue, reason: '$where $what: $id a chip too');
                expect(scaleOf(tester, id), closeTo(1.0, 0.01), reason: '$where $what: $id at full size');
              }
              expectWholeWords(tester, reason: '$where $what');
            }
          }
        });
      }
    }
  }

  // A screen reader says "selected" or "not selected" on every choice: never no state at all.
  Tristate selected(WidgetTester tester, String id) =>
      tester.getSemantics(byId(id)).getSemanticsData().flagsCollection.isSelected;

  for (final (where, language, width, textScale, shown) in [
    // Summary's Week / Month are a pill in every language and size.
    ('chips', 'de', 320.0, 2.0, ['Timeline', 'the add sheet']),
    ('a pill', 'en', 360.0, 1.0, rows.keys.toList()),
  ]) {
    testWidgets('as $where: the same selection, read the same way, and a tap picks', (tester) async {
      for (final what in shown) {
        final ids = rows[what]!;
        await show(tester, language, width, textScale, what);
        expect(chips(ids.first), where == 'chips', reason: '$what as $where');
        expect([for (final id in ids) selected(tester, id)], [Tristate.isTrue, for (final _ in ids.skip(1)) Tristate.isFalse],
            reason: what);
        await tester.tapId(ids.last);
        expect([for (final id in ids) selected(tester, id)], [for (final _ in ids.skip(1)) Tristate.isFalse, Tristate.isTrue],
            reason: '$what after a tap');
        for (final id in ids) {
          final data = tester.getSemantics(byId(id)).getSemanticsData();
          expect(data.hasAction(SemanticsAction.tap), isTrue, reason: '$what $id taps');
          expect(data.flagsCollection.isButton, isTrue, reason: '$what $id a button');
        }
      }
    });
  }
}
