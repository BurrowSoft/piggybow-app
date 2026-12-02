// Goldens: pig tips' consent sheet in German, at 320 dp ×2, light and dark:
// the translated texts a language shows once they're approved, for a look
// at the wording before then.
@Tags(['golden'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/tips/pig_tips.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

void main() {
  setUpAll(loadAppFonts);

  for (final c in layoutCases.where((c) => c.takesGolden)) {
    testWidgets('TL1 the consent sheet in German ($c)', (tester) async {
      setLayout(tester, c);
      final app = TestApp(
        shippedLocales: AppConfig.shippedLanguages,
        // The phone's language: the app follows it.
        deviceLanguage: 'de',
        deviceLocaleName: 'de_DE',
        pigTips: FakePigTips(),
      )..prefs.appearance = c.appearance;
      await tester.runAsync(app.openJournal);
      await app.pump(tester, location: '/me');
      for (var i = 0; i < 60 && byId('me-screen').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      await tester.tapId('me-pig-tips');
      tester.expectScreen('tips-sheet');
      expect(
        find.descendant(
          of: byId('tips-sheet'),
          matching: find.text(lookupAppLocalizations(const Locale('de')).tipsSheetTitle),
        ),
        findsOneWidget,
      );
      await expectSoundLayout(tester, reason: 'TL1 de');
      await expectLayoutGoldens(
        tester,
        c,
        find.descendant(of: byId('tips-sheet'), matching: find.byType(Scrollable)).first,
        screen: 'me',
        state: 'tips-sheet-de',
        stateId: 'TL1',
      );
    });
  }
}
