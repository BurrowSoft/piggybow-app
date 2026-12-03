// Goldens: category plans (feature 37), for PB UX & PM's look: the page
// with two plans set (CP1, and in German, CP1b), the plan dialog with Remove
// (CP2), and Summary's current month with its Monthly plans card: one under
// its plan, one reached, one untouched (CP3). At 360 dp ×1 and 320 dp ×2,
// light and dark (CP1b at 320 ×2); every state's layout is checked in every
// case of the matrix.
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';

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

  Finder listIn(String id) =>
      find.descendant(of: byId(id), matching: find.byType(Scrollable)).first;

  bool shoots(LayoutCase c) =>
      c.takesGolden || (c.width == 360 && c.textScale == 1);

  /// Tests run on Friday 2 October 2026 in Bangkok.
  Future<TestApp> open(
    WidgetTester tester,
    LayoutCase c, {
    String location = '/',
    Future<void> Function(TestApp app)? seed,
    TestApp? app,
  }) async {
    setLayout(tester, c);
    final a = (app ?? TestApp())..prefs.appearance = c.appearance;
    await tester.runAsync(a.openJournal);
    if (seed != null) await tester.runAsync(() => seed(a));
    await a.pump(tester, location: location);
    await tester.pumpAndSettle();
    return a;
  }

  /// Food & drinks with a plan, Transport with one; and, for Summary,
  /// Groceries with one untouched, Food half way and Transport past its plan.
  Future<void> plans(TestApp app, {bool spends = false}) async {
    await app.journal.setCategoryPlan('food', 300000);
    await app.journal.setCategoryPlan('transport', 120000);
    if (!spends) return;
    await app.journal.setCategoryPlan('groceries', 50000);
    Future<void> spend(SpendCategory category, int minor, String day) =>
        app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: minor,
          currency: app.currency,
          localDate: day,
          category: category,
        );
    await spend(SpendCategory.food, 150000, '2026-10-01');
    await spend(SpendCategory.transport, 130000, '2026-10-02');
  }

  Future<void> page(WidgetTester tester) async {
    await settle(tester, byId('me-happy'));
    await tester.revealId('me-category-plans');
    await tester.tapId('me-category-plans');
    await settle(tester, byId('category-plans-screen'));
  }

  Future<void> shot(
    WidgetTester tester,
    LayoutCase c, {
    required String screen,
    required String state,
    required String id,
    Finder? scrollable,
    bool always = false,
  }) async {
    await expectSoundLayout(tester, reason: '$id $c');
    if (!(shoots(c) || always)) return;
    if (scrollable == null) {
      await expectLayoutGolden(
        tester,
        c,
        screen: screen,
        state: state,
        stateId: id,
      );
    } else {
      await expectLayoutGoldens(
        tester,
        c,
        scrollable,
        screen: screen,
        state: state,
        stateId: id,
      );
    }
  }

  for (final c in layoutCases) {
    testWidgets('CP1 the page, two plans set ($c)', (tester) async {
      await open(tester, c, location: '/me', seed: plans);
      await page(tester);
      await shot(
        tester,
        c,
        screen: 'category-plans',
        state: 'two-set',
        id: 'CP1',
        scrollable: listIn('category-plans-screen'),
      );
    });

    testWidgets('CP2 the plan dialog, with Remove plan ($c)', (tester) async {
      await open(tester, c, location: '/me', seed: plans);
      await page(tester);
      await tester.tapId('category-plan-food');
      await tester.pumpAndSettle();
      // The field's focus: the keyboard stays out of a golden.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await shot(
        tester,
        c,
        screen: 'category-plans',
        state: 'dialog',
        id: 'CP2',
      );
    });

    testWidgets("CP3 Summary's Monthly plans card ($c)", (tester) async {
      await open(tester, c, seed: (app) => plans(app, spends: true));
      await tester.tapId('tab-summary');
      await settle(tester, byId('sum-period-label'));
      await tester.tapId('sum-month');
      await tester.pumpAndSettle();
      await tester.revealId('sum-plans');
      // At ×2 the card is taller than the screen: its top at the top.
      await Scrollable.ensureVisible(
        tester.element(byId('sum-plans')),
        alignment: c.textScale > 1 ? 0 : 0.5,
      );
      await tester.pumpAndSettle();
      await shot(
        tester,
        c,
        screen: 'summary',
        state: 'month-plans',
        id: 'CP3',
      );
    });
  }

  for (final c in layoutCases.where((c) => c.takesGolden)) {
    testWidgets('CP1b the page in German ($c)', (tester) async {
      final app = TestApp(
        shippedLocales: AppConfig.shippedLanguages,
        deviceLanguage: 'de',
        deviceCountry: 'DE',
        deviceLocaleName: 'de_DE',
        currency: 'EUR',
      );
      await open(tester, c, location: '/me', app: app, seed: plans);
      await page(tester);
      await shot(
        tester,
        c,
        screen: 'category-plans',
        state: 'two-set-de',
        id: 'CP1b',
        scrollable: listIn('category-plans-screen'),
        always: true,
      );
    });
  }
}
