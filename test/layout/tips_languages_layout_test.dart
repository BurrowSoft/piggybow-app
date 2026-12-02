import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/tips/pig_tips.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

/// Pig tips in every language the app ships, through the layout matrix: the
/// consent sheet, Home with a written tip, and the Report sheet. Until now
/// only English showed them; each language's texts are offered once they're
/// approved, so they must already lay out whole.
void main() {
  setUpAll(loadAppFonts);

  const country = {'en': 'US', 'de': 'DE', 'es': 'ES', 'fr': 'FR', 'pt': 'BR'};
  /// A written tip in each language, as the server gives them.
  const tipText = {
    'en': 'You could keep one evening this week for something that feels worth it.',
    'de': 'Vielleicht gönnst du dir diese Woche einen ruhigen Abend zu Hause.',
    'es': 'Quizás podrías guardar un poco para un gusto que valga la pena.',
    'fr': 'Tu pourrais garder une soirée tranquille pour toi cette semaine.',
    'pt': 'Talvez você possa guardar um pouco para algo que valha a pena.',
  };
  WrittenTip written(String locale) =>
      WrittenTip(day: '2026-10-02', text: tipText[locale]!, model: 'claude-sonnet-5-5', sig: 'sig-1');

  Future<void> open(
    WidgetTester tester,
    LayoutCase c, {
    required String locale,
    required PigTips tips,
    String? location,
  }) async {
    setLayout(tester, c);
    final app = TestApp(
      shippedLocales: AppConfig.shippedLanguages,
      // The phone's language: the app follows it.
      deviceLanguage: locale,
      deviceLocaleName: '${locale}_${country[locale]}',
      pigTips: tips,
    )..prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    await app.pump(tester, location: location);
    final ready = byId(location == null ? 'home-idea' : 'me-screen');
    for (var i = 0; i < 60 && ready.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// [id]'s row in the middle of its screen.
  Future<void> centre(WidgetTester tester, String id) async {
    await tester.revealId(id);
    await Scrollable.ensureVisible(tester.element(byId(id)), alignment: 0.5);
    await tester.pumpAndSettle();
  }

  /// The checks on the whole of [sheetId], scrolled top to bottom.
  Future<void> checkScrolled(WidgetTester tester, String sheetId, String state) async {
    final list = find
        .descendant(of: byId(sheetId), matching: find.byType(Scrollable))
        .first;
    final position = tester.state<ScrollableState>(list).position;
    position.jumpTo(0);
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await expectSoundLayout(tester, reason: '$state at ${position.pixels.round()}');
      if (position.pixels >= position.maxScrollExtent) break;
      position.jumpTo(
        (position.pixels + position.viewportDimension * 0.7).clamp(0.0, position.maxScrollExtent),
      );
      await tester.pump();
    }
  }

  void expectIn(String text, String screenId, String locale) => expect(
    find.descendant(of: byId(screenId), matching: find.text(text)),
    findsWidgets,
    reason: '$screenId in $locale',
  );

  for (final locale in AppConfig.shippedLanguages) {
    final l10n = lookupAppLocalizations(Locale(locale));
    for (final c in layoutCases) {
      testWidgets('TL1 the consent sheet ($locale, $c)', (tester) async {
        await open(tester, c, locale: locale, tips: FakePigTips(), location: '/me');
        await tester.tapId('me-pig-tips');
        tester.expectScreen('tips-sheet');
        expectIn(l10n.tipsSheetTitle, 'tips-sheet', locale);
        await checkScrolled(tester, 'tips-sheet', 'TL1 $locale');
      });

      testWidgets('TL2 Home with a written tip ($locale, $c)', (tester) async {
        await open(tester, c, locale: locale, tips: FakePigTips(on: true, tip: written(locale)));
        await centre(tester, 'home-idea');
        await expectSoundLayout(tester, reason: 'TL2 $locale');
      });

      testWidgets('TL3 the Report sheet ($locale, $c)', (tester) async {
        await open(tester, c, locale: locale, tips: FakePigTips(on: true, tip: written(locale)));
        await centre(tester, 'home-idea');
        await tester.tapId('home-idea-report');
        tester.expectScreen('tip-report-sheet');
        await checkScrolled(tester, 'tip-report-sheet', 'TL3 $locale');
      });

      testWidgets('TL4 tips turned off: the snackbar ($locale, $c)', (tester) async {
        await open(tester, c, locale: locale, tips: FakePigTips(on: true), location: '/me');
        await centre(tester, 'me-pig-tips');
        await tester.tapId('me-pig-tips');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 750));
        expect(find.text(l10n.pigTipsOffNote), findsOneWidget, reason: 'the snackbar in $locale');
        await expectSoundLayout(tester, reason: 'TL4 $locale');
      });
    }
  }

  // The consent sheet's title: whole words always. German's "Schweinchen" is
  // wider than the line at 320 dp, text ×2, so that title alone scales down,
  // just enough; at 360 dp, and in English, it keeps the text's size.
  double titleScale(WidgetTester tester, String title) =>
      tester.widget<Text>(find.text(title)).textScaler!.scale(1);

  for (final (locale, width, scaled) in [('de', 320.0, true), ('de', 360.0, false), ('en', 320.0, false)]) {
    testWidgets('TL5 the sheet title in $locale at ${width.toInt()} dp, text ×2: '
        '${scaled ? '"Schweinchen" whole, the title a little smaller' : 'its size'}', (tester) async {
      final title = lookupAppLocalizations(Locale(locale)).tipsSheetTitle;
      await open(
        tester,
        LayoutCase(width, 2, Brightness.light),
        locale: locale,
        tips: FakePigTips(),
        location: '/me',
      );
      await tester.tapId('me-pig-tips');
      tester.expectScreen('tips-sheet');
      final scale = titleScale(tester, title);
      if (scaled) {
        expect(scale, lessThan(2));
        expect(scale, greaterThan(1.75), reason: 'just enough, not much');
      } else {
        expect(scale, 2);
      }
      await expectSoundLayout(tester, reason: 'TL5 $locale $width');
    });
  }
}
