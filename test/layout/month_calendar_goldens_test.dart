// Goldens: the month calendar (feature 36, Plus), for PB UX & PM's look:
// a full month with every kind of day (MC1, and in German, MC1b) and a
// day's sheet with its entries (MC2). At 360 dp ×1 and 320 dp ×2, light
// and dark (MC1b at 320 ×2); every state's layout is checked in every case
// of the matrix.
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/features/plus/fake_plus_store.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';
import 'package:piggybow/features/plus/plus_store.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

void main() {
  const owned = PlusProof(token: 't1', productId: plusPlayProductId);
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

  /// September with every kind of day, and 1 and 2 October.
  Future<void> days(TestApp app) async {
    Future<void> spend(
      String day,
      int minor,
      SpendCategory category, [
      Feeling? feeling,
    ]) => app.journal.addEntry(
      type: EntryType.spent,
      amountMinor: minor,
      currency: app.currency,
      localDate: day,
      category: category,
      feeling: feeling,
      note: '',
    );
    Future<void> save(String day, int minor) => app.journal.addEntry(
      type: EntryType.saved,
      amountMinor: minor,
      currency: app.currency,
      localDate: day,
    );
    await spend('2026-09-01', 4500, SpendCategory.food, Feeling.worthIt);
    await spend('2026-09-02', 32000, SpendCategory.shopping, Feeling.notSure);
    await save('2026-09-02', 50000);
    await app.journal.markNothingDay('2026-09-03');
    await spend('2026-09-04', 1200, SpendCategory.transport);
    await spend('2026-09-07', 6000, SpendCategory.food, Feeling.worthIt);
    await spend('2026-09-07', 15000, SpendCategory.fun, Feeling.notSure);
    await spend('2026-09-07', 9000, SpendCategory.shopping, Feeling.notReally);
    await spend('2026-09-10', 25000, SpendCategory.fun, Feeling.notReally);
    await spend('2026-09-15', 3500, SpendCategory.food, Feeling.worthIt);
    await spend('2026-09-15', 8000, SpendCategory.shopping, Feeling.notReally);
    await app.journal.markNothingDay('2026-09-21');
    await spend('2026-09-24', 2400, SpendCategory.food, Feeling.worthIt);
    await save('2026-09-28', 100000);
    await spend('2026-10-01', 4500, SpendCategory.food, Feeling.worthIt);
    await spend('2026-10-01', 1200, SpendCategory.transport, Feeling.worthIt);
    await spend('2026-10-01', 15000, SpendCategory.fun, Feeling.notSure);
    await save('2026-10-01', 50000);
    await app.journal.markNothingDay('2026-10-02');
  }

  /// Timeline's calendar, Plus on, the days above; tests run on Friday 2
  /// October 2026 in Bangkok.
  Future<TestApp> open(WidgetTester tester, LayoutCase c, {TestApp? app}) async {
    setLayout(tester, c);
    final a = (app ??
        TestApp(
          config: const AppConfig(flavor: Flavor.staging, plusEnabled: true),
          plus: PlusEntitlement(
            store: FakePlusStore()..owns = const [owned],
            hint: MemoryPlusHint(),
            clock: testClock,
          ),
        ))..prefs.appearance = c.appearance;
    await tester.runAsync(a.openJournal);
    await tester.runAsync(() => days(a));
    await a.pump(tester, location: '/timeline');
    await settle(tester, byId('tl-view'));
    await tester.tapId('tl-view');
    await settle(tester, byId('cal-month'));
    return a;
  }

  Future<void> shot(
    WidgetTester tester,
    LayoutCase c, {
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
        screen: 'calendar',
        state: state,
        stateId: id,
      );
    } else {
      await expectLayoutGoldens(
        tester,
        c,
        scrollable,
        screen: 'calendar',
        state: state,
        stateId: id,
      );
    }
  }

  for (final c in layoutCases) {
    testWidgets('MC1 a month with every kind of day ($c)', (tester) async {
      await open(tester, c);
      await tester.tapId('cal-prev');
      await tester.pumpAndSettle();
      await shot(
        tester,
        c,
        state: 'september',
        id: 'MC1',
        scrollable: listIn('cal-view'),
      );
    });

    testWidgets("MC2 a day's sheet ($c)", (tester) async {
      await open(tester, c);
      await tester.tapId('cal-day-2026-10-01');
      await settle(tester, byId('cal-day-sheet'));
      await shot(tester, c, state: 'day-sheet', id: 'MC2');
    });
  }

  for (final c in layoutCases.where((c) => c.takesGolden)) {
    testWidgets('MC1b the month in German ($c)', (tester) async {
      final app = TestApp(
        shippedLocales: AppConfig.shippedLanguages,
        deviceLanguage: 'de',
        deviceCountry: 'DE',
        deviceLocaleName: 'de_DE',
        currency: 'EUR',
        config: const AppConfig(flavor: Flavor.staging, plusEnabled: true),
        plus: PlusEntitlement(
          store: FakePlusStore()..owns = const [owned],
          hint: MemoryPlusHint(),
          clock: testClock,
        ),
      );
      await open(tester, c, app: app);
      await tester.tapId('cal-prev');
      await tester.pumpAndSettle();
      await shot(
        tester,
        c,
        state: 'september-de',
        id: 'MC1b',
        scrollable: listIn('cal-view'),
        always: true,
      );
    });
  }
}
