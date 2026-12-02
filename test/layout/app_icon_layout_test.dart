import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/features/plus/fake_plus_store.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

/// Feature 44, the app icon, through the layout matrix in English and in
/// German (its longest words: "Überglücklich", and the Android line): the
/// picker without Plus (a "Plus" beside three icons, and the Android line),
/// and Me's row once Plus has ended with Delighted chosen.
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

  /// Me, in a build with Plus and with Plus off, in [locale].
  Future<void> open(
    WidgetTester tester,
    LayoutCase c, {
    required String locale,
    String? stored,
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
    await tester.pumpAndSettle();
  }

  /// The checks on the whole sheet, scrolled top to bottom.
  Future<void> checkScrolled(WidgetTester tester, String state) async {
    final list = find
        .descendant(of: byId('app-icon-sheet'), matching: find.byType(Scrollable))
        .first;
    final position = tester.state<ScrollableState>(list).position;
    position.jumpTo(0);
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await expectSoundLayout(
        tester,
        reason: '$state at ${position.pixels.round()}',
      );
      if (position.pixels >= position.maxScrollExtent) break;
      position.jumpTo(
        (position.pixels + position.viewportDimension * 0.7).clamp(
          0.0,
          position.maxScrollExtent,
        ),
      );
      await tester.pump();
    }
  }

  for (final locale in ['en', 'de']) {
    for (final c in layoutCases) {
      testWidgets('AI1 the picker without Plus, on Android ($locale, $c)', (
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
        expect(byId('app-icon-android-note'), findsOneWidget);
        await checkScrolled(tester, 'AI1 $locale');
      });

      testWidgets("AI2 Me's row after Plus ended, Delighted chosen ($locale, $c)", (
        tester,
      ) async {
        await open(tester, c, locale: locale, stored: 'delighted');
        expect(
          find.descendant(
            of: byId('me-app-icon'),
            matching: find.text(
              locale == 'de'
                  ? 'Vorerst Glücklich · Überglücklich kommt mit Plus zurück'
                  : 'Happy for now · Delighted comes back with Plus',
            ),
          ),
          findsOneWidget,
          reason: 'the row in $locale',
        );
        await expectSoundLayout(tester, reason: 'AI2 $locale');
      });
    }
  }
}
