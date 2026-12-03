// Goldens: a reached goal's share preview (feature 38), for PB UX & PM's
// look: amounts off (GS1) and on (GS2), at 360 dp ×1 and 320 dp ×2, light
// and dark, and in German at 320 ×2 (GS1b). Every state's layout is checked
// in every case of the matrix. The goal-reached moment's and the reached
// page's new button show in their own goldens (home_goal_layout_test,
// goal_screens).
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';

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

  bool shoots(LayoutCase c) =>
      c.takesGolden || (c.width == 360 && c.textScale == 1);

  /// "A bike for the weekend trips" reached today (tests run on Friday 2
  /// October 2026 in Bangkok), past its target; the pig named Mochi. The
  /// preview open.
  Future<void> open(WidgetTester tester, LayoutCase c, {TestApp? app}) async {
    setLayout(tester, c);
    final a = (app ?? TestApp())..prefs.appearance = c.appearance;
    await tester.runAsync(a.openJournal);
    await tester.runAsync(() async {
      await a.prefs.setPigName('Mochi');
      final t = DateTime.utc(2026, 9, 1);
      await a.journal.putGoal(
        Goal(
          id: 'g1',
          name: 'A bike for the weekend trips',
          targetMinor: 1200000,
          createdAt: t,
          updatedAt: t,
        ),
      );
      for (final (day, minor) in [('2026-10-01', 800000), ('2026-10-02', 450000)]) {
        await a.journal.addEntry(
          type: EntryType.saved,
          amountMinor: minor,
          currency: a.currency,
          localDate: day,
          goalId: 'g1',
        );
      }
    });
    await a.pump(tester, location: '/me/reached/g1');
    await settle(tester, byId('goal-share'));
    await tester.tapId('goal-share');
    await settle(tester, byId('goal-share-card'));
  }

  Future<void> shot(
    WidgetTester tester,
    LayoutCase c,
    String state,
    String id, {
    bool always = false,
  }) async {
    await expectSoundLayout(tester, reason: '$id $c');
    if (!(shoots(c) || always)) return;
    await expectLayoutGoldens(
      tester,
      c,
      find
          .descendant(
            of: byId('goal-share-screen'),
            matching: find.byType(Scrollable),
          )
          .first,
      screen: 'goal-share',
      state: state,
      stateId: id,
    );
  }

  for (final c in layoutCases) {
    testWidgets('GS1 the preview, amounts off ($c)', (tester) async {
      await open(tester, c);
      await shot(tester, c, 'amounts-off', 'GS1');
    });

    testWidgets('GS2 the preview, amounts on ($c)', (tester) async {
      await open(tester, c);
      await tester.tapId('goal-share-amounts');
      await tester.pumpAndSettle();
      await shot(tester, c, 'amounts-on', 'GS2');
    });
  }

  for (final c in layoutCases.where((c) => c.takesGolden)) {
    testWidgets('GS1b the preview in German, amounts on ($c)', (tester) async {
      final app = TestApp(
        shippedLocales: AppConfig.shippedLanguages,
        deviceLanguage: 'de',
        deviceCountry: 'DE',
        deviceLocaleName: 'de_DE',
        currency: 'EUR',
      );
      await open(tester, c, app: app);
      await tester.tapId('goal-share-amounts');
      await tester.pumpAndSettle();
      await shot(tester, c, 'amounts-on-de', 'GS1b', always: true);
    });
  }
}
