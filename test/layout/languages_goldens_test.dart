// Goldens: the app in German, whose long words are the hardest fit, at
// 320 dp and text ×2, light and dark, for a person to look at: Home with a
// week of data (LG1, its top and its end), the Add sheet with its grid in
// view (LG2) and at its longest name, Gifts (LG2b), and the top of Me (LG3). Their layout in every case, and in
// every new language, is checked in languages_layout_test.dart.
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/features/plus/fake_plus_store.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/pig/pig_mood.dart' show HappyPick;

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'home_offer.dart';
import 'layout_matrix.dart';
import 'stress.dart';

/// The build the layout suite runs in: Plus built in but not bought, so
/// Home's New goal, the grid's Add category and Me's Plus rows show; and
/// the help, terms and privacy links.
const _plusBuild = AppConfig(
  flavor: Flavor.staging,
  plusEnabled: true,
  supportUrl: 'https://example.invalid/support',
  termsUrl: 'https://example.invalid/terms',
  privacyUrl: 'https://example.invalid/privacy',
);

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

  /// Pumps frames until [f] shows, then lets the rest settle.
  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Finder listOf(String screenId) => find
      .descendant(of: byId(screenId), matching: find.byType(Scrollable))
      .first;

  /// A phone set to German, in Germany, keeping euros.
  TestApp german(LayoutCase c) => TestApp(
    shippedLocales: AppConfig.shippedLanguages,
    deviceLanguage: 'de',
    deviceCountry: 'DE',
    deviceLocaleName: 'de_DE',
    currency: 'EUR',
    config: _plusBuild,
    plus: PlusEntitlement(
      store: FakePlusStore(),
      hint: MemoryPlusHint(),
      clock: testClock,
    ),
  )..prefs.appearance = c.appearance;

  /// The screen is in German: a golden named for German but showing
  /// English would mislead whoever looks at it.
  void expectGerman(WidgetTester tester, Finder screen) => expect(
    Localizations.localeOf(tester.element(screen)).languageCode,
    'de',
    reason: 'shown in German',
  );

  /// Home's week, as the layout suite has it: a goal with a save toward it
  /// today, a plan, a spend this week that felt worth it, and yesterday's
  /// spend with no feeling yet, which Home asks about.
  Future<void> week(TestApp app) async {
    final t = DateTime.utc(2026, 9, 20);
    await app.journal.putGoal(
      Goal(
        id: 'g1',
        name: goal40,
        targetMinor: 100000,
        createdAt: t,
        updatedAt: t,
      ),
    );
    await app.journal.setPlanMinor(20000);
    await app.journal.addEntry(
      type: EntryType.spent,
      amountMinor: 4550,
      currency: app.currency,
      localDate: '2026-09-29',
      category: SpendCategory.groceries,
      feeling: Feeling.worthIt,
    );
    await app.journal.addEntry(
      type: EntryType.saved,
      amountMinor: 32000,
      currency: app.currency,
      localDate: '2026-10-02',
    );
    await app.journal.addEntry(
      type: EntryType.spent,
      amountMinor: 1250,
      currency: app.currency,
      localDate: '2026-10-01',
      category: SpendCategory.transport,
    );
  }

  Future<void> openHome(WidgetTester tester, LayoutCase c) async {
    setLayout(tester, c);
    final app = german(c);
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() => week(app));
    await app.pump(tester);
    await settle(tester, byId('home-pig-line'));
    expectGerman(tester, byId('home-screen'));
  }

  // The reminder offer first, at rest, in German too: at 360 dp, text ×1,
  // the pig and its line still whole under it.
  for (final c in layoutCases.where(
    (c) => c.width == 360 && c.textScale == 1,
  )) {
    testWidgets('LG1b Home in German at rest: the offer first ($c)', (
      tester,
    ) async {
      await openHome(tester, c);
      expect(byId('home-reminder-yes'), findsOneWidget);
      expectOfferAtRest(tester, c, 'LG1b');
      await expectLayoutGolden(
        tester,
        c,
        screen: 'home',
        state: 'de-offer-rest',
        stateId: 'LG1b',
      );
    });
  }

  for (final c in layoutCases.where((c) => c.takesGolden)) {
    // The offer's title in Spanish, the longest beside the close icon:
    // "¿Un pequeño recordatorio?" keeps its words whole, its "?" never alone
    // on a line.
    testWidgets('LG1c Home in Spanish: the reminder offer at the top ($c)', (
      tester,
    ) async {
      setLayout(tester, c);
      final app = TestApp(
        shippedLocales: AppConfig.shippedLanguages,
        deviceLanguage: 'es',
        deviceCountry: 'ES',
        deviceLocaleName: 'es_ES',
        currency: 'EUR',
        config: _plusBuild,
        plus: PlusEntitlement(
          store: FakePlusStore(),
          hint: MemoryPlusHint(),
          clock: testClock,
        ),
      )..prefs.appearance = c.appearance;
      await tester.runAsync(app.openJournal);
      await tester.runAsync(() => week(app));
      await app.pump(tester);
      await settle(tester, byId('home-reminder-later'));
      expect(
        Localizations.localeOf(tester.element(byId('home-screen'))).languageCode,
        'es',
        reason: 'shown in Spanish',
      );
      expect(find.text('¿Un pequeño recordatorio?'), findsOneWidget);
      expectOfferAtRest(tester, c, 'LG1c');
      await expectLayoutGolden(
        tester,
        c,
        screen: 'home',
        state: 'es-offer',
        stateId: 'LG1c',
      );
    });

    testWidgets('LG1 Home in German: a week of data ($c)', (tester) async {
      await openHome(tester, c);
      await expectLayoutGoldens(
        tester,
        c,
        listOf('home-screen'),
        screen: 'home',
        state: 'de',
        stateId: 'LG1',
      );
    });

    testWidgets('LG2 the Add sheet in German: a spend, its grid in view ($c)', (
      tester,
    ) async {
      await openHome(tester, c);
      await tester.tapId('home-add');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      // The whole grid in view: its first row at the top of the sheet's list.
      await Scrollable.ensureVisible(tester.element(byId('add-cat-food')));
      await tester.pumpAndSettle();
      await expectLayoutGolden(
        tester,
        c,
        screen: 'add',
        state: 'de',
        stateId: 'LG2',
      );
    });

    testWidgets('LG2b the Add sheet in German: the grid at Gifts, its longest '
        'name ($c)', (tester) async {
      await openHome(tester, c);
      await tester.tapId('home-add');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      // "Geschenke & Spenden", the grid's longest German name, in the middle
      // of the view with the rows around it.
      await Scrollable.ensureVisible(
        tester.element(byId('add-cat-gifts')),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: byId('add-cat-gifts'),
          matching: find.text('Geschenke & Spenden'),
        ),
        findsOneWidget,
      );
      await expectLayoutGolden(
        tester,
        c,
        screen: 'add',
        state: 'de-gifts',
        stateId: 'LG2b',
      );
    });

    testWidgets('LG3 Me in German: its top ($c)', (tester) async {
      setLayout(tester, c);
      final app = german(c);
      await tester.runAsync(app.openJournal);
      await tester.runAsync(() async {
        await app.journal.setPicks(HappyPick.values.toSet());
        await app.journal.setPlanMinor(150000);
      });
      await app.pump(tester, location: '/me');
      await settle(tester, byId('me-happy'));
      expectGerman(tester, byId('me-screen'));
      await settleForGolden(tester, listOf('me-screen'), end: false);
      await expectLayoutGolden(
        tester,
        c,
        screen: 'me',
        state: 'de',
        stateId: 'LG3',
      );
    });
  }
}
