// Goldens: feature 44, the app icon, at 320 dp ×2, light and dark: the
// picker without Plus on Android (the four pigs, a "Plus" beside three, the
// Android line), in English and in German (its longest names, every one
// beside its picture), and Me's row once Plus has ended with Delighted
// chosen.
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/features/plus/fake_plus_store.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

void main() {
  setUpAll(loadAppFonts);
  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Piggybow',
      packageName: 'com.burrowsoft.piggybow',
      version: '0.1.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// Me, in a build with Plus and with Plus off, its App icon row in the
  /// middle of the screen.
  Future<void> open(
    WidgetTester tester,
    LayoutCase c, {
    String? stored,
    String locale = 'en',
  }) async {
    setLayout(tester, c);
    final app = TestApp(
      shippedLocales: AppConfig.shippedLanguages,
      // The phone's language: the app follows it.
      deviceLanguage: locale,
      deviceLocaleName: locale == 'de' ? 'de_DE' : 'en_US',
      config: const AppConfig(flavor: Flavor.staging, plusEnabled: true),
      plus: PlusEntitlement(
        store: FakePlusStore(),
        hint: MemoryPlusHint(),
        clock: testClock,
      ),
    )..prefs.appearance = c.appearance;
    if (stored != null) app.prefs.appIcon = stored;
    await tester.runAsync(app.openJournal);
    await app.pump(tester, location: '/me');
    await settle(tester, byId('me-screen'));
    await tester.revealId('me-app-icon');
    await Scrollable.ensureVisible(
      tester.element(byId('me-app-icon')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
  }

  for (final c in layoutCases.where((c) => c.takesGolden)) {
    for (final (id, locale) in [('AI1', 'en'), ('AI3', 'de')]) {
      testWidgets('$id the picker without Plus, on Android ($locale, $c)', (
        tester,
      ) async {
        await open(tester, c, locale: locale);
        await tester.tapId('me-app-icon');
        tester.expectScreen('app-icon-sheet');
        expect(
          find.descendant(
            of: byId('app-icon-sheet'),
            matching: find.text(locale == 'de' ? 'App-Symbol' : 'App icon'),
          ),
          findsOneWidget,
          reason: 'the picker in $locale',
        );
        await expectSoundLayout(tester, reason: id);
        await expectLayoutGoldens(
          tester,
          c,
          find
              .descendant(
                of: byId('app-icon-sheet'),
                matching: find.byType(Scrollable),
              )
              .first,
          screen: 'me',
          state: locale == 'en' ? 'app-icon-picker' : 'app-icon-picker-$locale',
          stateId: id,
        );
      });
    }

    testWidgets("AI2 Me's row after Plus ended, Delighted chosen ($c)", (
      tester,
    ) async {
      await open(tester, c, stored: 'delighted');
      await expectSoundLayout(tester, reason: 'AI2');
      await expectLayoutGolden(
        tester,
        c,
        screen: 'me',
        state: 'app-icon-ended',
        stateId: 'AI2',
      );
    });
  }
}
