// Goldens: gentle challenges (feature 41), for PB UX & PM's look: the page
// with none on (CH1, and in German, CH1b), with one on and one done (CH2),
// Home's quiet line (CH3) and the pig's moment when one is done (CH4). At
// 360 dp ×1 and 320 dp ×2, light and dark (CH1b and CH4 at 320 ×2); every
// state's layout is checked in every case of the matrix.
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/challenges/challenges.dart';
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

  Future<void> page(WidgetTester tester) async {
    await settle(tester, byId('me-happy'));
    await tester.tapId('me-challenges');
    await settle(tester, byId('challenges-screen'));
  }

  /// "Note 7 days" on with 3 days, and a no-spend weekend done in September.
  Future<void> oneOnOneDone(TestApp app) async {
    await app.journal.startChallenge(
      ChallengeKind.noSpendWeekend,
      today: '2026-09-25',
    );
    await app.journal.markNothingDay('2026-09-26');
    await app.journal.markNothingDay('2026-09-27');
    await app.journal.finishChallenge(today: '2026-09-27');
    await app.journal.startChallenge(
      ChallengeKind.noteSevenDays,
      today: '2026-09-30',
    );
    for (final day in ['2026-09-30', '2026-10-01', '2026-10-02']) {
      await app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 4500,
        currency: app.currency,
        localDate: day,
        category: SpendCategory.food,
      );
    }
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
    testWidgets('CH1 the page, none on ($c)', (tester) async {
      await open(tester, c, location: '/me');
      await page(tester);
      await shot(
        tester,
        c,
        screen: 'challenges',
        state: 'none-on',
        id: 'CH1',
        scrollable: listIn('challenges-screen'),
      );
    });

    testWidgets('CH2 the page, one on and one done ($c)', (tester) async {
      await open(tester, c, location: '/me', seed: oneOnOneDone);
      await page(tester);
      await shot(
        tester,
        c,
        screen: 'challenges',
        state: 'one-on',
        id: 'CH2',
        scrollable: listIn('challenges-screen'),
      );
    });

    testWidgets("CH3 Home's quiet line ($c)", (tester) async {
      await open(tester, c, seed: oneOnOneDone);
      await settle(tester, byId('home-week'));
      await tester.revealId('home-challenge');
      await tester.ensureVisible(byId('home-challenge'));
      await tester.pumpAndSettle();
      await shot(tester, c, screen: 'home', state: 'challenge-line', id: 'CH3');
    });
  }

  for (final c in layoutCases.where((c) => c.takesGolden)) {
    testWidgets('CH1b the page in German ($c)', (tester) async {
      final app = TestApp(
        shippedLocales: AppConfig.shippedLanguages,
        deviceLanguage: 'de',
        deviceCountry: 'DE',
        deviceLocaleName: 'de_DE',
        currency: 'EUR',
      );
      await open(tester, c, location: '/me', app: app);
      await page(tester);
      await shot(
        tester,
        c,
        screen: 'challenges',
        state: 'none-on-de',
        id: 'CH1b',
        scrollable: listIn('challenges-screen'),
        always: true,
      );
    });

    testWidgets("CH4 the pig's moment: a challenge done ($c)", (tester) async {
      await open(
        tester,
        c,
        seed: (app) async {
          await app.journal.startChallenge(
            ChallengeKind.noSpendWeekend,
            today: '2026-10-02',
          );
          await app.journal.markNothingDay('2026-10-03');
          await app.journal.markNothingDay('2026-10-04');
        },
      );
      await settle(tester, byId('home-week'));
      await shot(
        tester,
        c,
        screen: 'home',
        state: 'challenge-done',
        id: 'CH4',
        always: true,
      );
    });
  }
}
