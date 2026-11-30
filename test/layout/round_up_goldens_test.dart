// Goldens: round-up saves (feature 28) at 320 dp ×2, light and dark, for the
// look: Home after a $4.40 spend, "Added" with "Round up and save $0.60
// toward Bike?" and its button (RU1); and Me's Money section with the
// switch on (RU2).
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/features/add/entry_sheet.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/money/money.dart';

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
  String usd(int minor) => formatMoney(minor, 'USD', 'en_US');
  final t = DateTime.utc(2026, 9, 20);

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Finder sheetList() => find
      .descendant(
        of: find.byType(EntrySheet),
        matching: find.byType(Scrollable),
      )
      .first;

  Future<TestApp> open(
    WidgetTester tester,
    LayoutCase c, {
    String location = '/home',
    bool german = false,
  }) async {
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
    await tester.runAsync(() async {
      await app.journal.setRoundUpOn(true);
      // Home without the reminder's one-time offer.
      await app.journal.answerReminderOffer();
      await app.journal.putGoal(
        Goal(
          id: 'g1',
          name: 'Bike',
          targetMinor: 50000,
          createdAt: t,
          updatedAt: t,
        ),
      );
    });
    await app.pump(tester, location: location);
    return app;
  }

  for (final c in layoutCases.where((c) => c.takesGolden)) {
    testWidgets('RU1 the round-up offer under "Added" ($c)', (tester) async {
      await open(tester, c);
      await settle(tester, byId('home-add'));
      await tester.tapId('home-add');
      await tester.enterId('add-amount', '4.40');
      await tester.scrollUntilVisible(
        byId('add-cat-food'),
        120,
        scrollable: sheetList(),
      );
      await tester.pumpAndSettle();
      await tester.tap(byId('add-cat-food'));
      await tester.pumpAndSettle();
      await tester.tapId('add-submit');
      await settle(tester, byId('added-round-up-save'));
      expect(
        find.text('Round up and save ${usd(60)} toward Bike?'),
        findsOneWidget,
      );
      await expectLayoutGolden(
        tester,
        c,
        screen: 'home',
        state: 'round-up-offer',
        stateId: 'RU1',
      );
    });

    testWidgets('RU1 in German: the offer and Save, whole words ($c)', (
      tester,
    ) async {
      await open(tester, c, german: true);
      await settle(tester, byId('home-add'));
      await tester.tapId('home-add');
      await tester.enterId('add-amount', '4,40');
      await tester.scrollUntilVisible(
        byId('add-cat-food'),
        120,
        scrollable: sheetList(),
      );
      await tester.pumpAndSettle();
      await tester.tap(byId('add-cat-food'));
      await tester.pumpAndSettle();
      await tester.tapId('add-submit');
      await settle(tester, byId('added-round-up-save'));
      // The offer names the goal (Home's goal card does too).
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.textContaining('Bike'),
        ),
        findsOneWidget,
      );
      await expectLayoutGolden(
        tester,
        c,
        screen: 'home',
        state: 'round-up-offer-de',
        stateId: 'RU1',
      );
    });

    testWidgets('RU2 Me → Money: Round-up saves, on ($c)', (tester) async {
      await open(tester, c, location: '/me');
      await settle(tester, byId('me-happy'));
      final list = find
          .descendant(of: byId('me-screen'), matching: find.byType(Scrollable))
          .first;
      // The list builds lazily: scrolled there, then the row centred.
      await tester.scrollUntilVisible(
        byId('me-round-up'),
        200,
        scrollable: list,
      );
      await Scrollable.ensureVisible(
        tester.element(byId('me-round-up')),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SwitchListTile>(
              find.descendant(
                of: byId('me-round-up'),
                matching: find.byType(SwitchListTile),
              ),
            )
            .value,
        isTrue,
      );
      await expectLayoutGolden(
        tester,
        c,
        screen: 'me',
        state: 'round-up-on',
        stateId: 'RU2',
      );
    });
  }
}
