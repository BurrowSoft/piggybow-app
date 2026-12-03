// Goldens: the wait list (feature 35), for PB UX & PM's look: the list
// empty (WL1) and with three wants (WL2), "Add something" (WL3), Home's
// card for a due want with one more waiting (WL4, and in German, WL4b),
// Summary's let-go line (WL5) and the monthly letter's (WL6). At 360 dp ×1
// and 320 dp ×2, light and dark (WL4b, WL5 and WL6 at 320 ×2); every
// state's layout is checked in every case of the matrix.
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

  /// The cases with goldens here: 360 dp ×1 too, beside the usual 320 ×2.
  bool shoots(LayoutCase c) =>
      c.takesGolden || (c.width == 360 && c.textScale == 1);

  /// Tests run on Friday 2 October 2026, 08:30 in Bangkok (THB, en_US).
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

  /// Three wants: one due today, one asking tomorrow, one in a week.
  Future<void> three(TestApp app) async {
    await app.journal.addWant(
      name: 'Noise-cancelling headphones for the bus',
      amountMinor: 249000,
      currency: 'THB',
      waitDays: 1,
      today: '2026-10-01',
    );
    await app.journal.addWant(
      name: 'A red bike',
      currency: 'THB',
      waitDays: 1,
      today: '2026-10-02',
    );
    await app.journal.addWant(
      name: 'Desk lamp',
      amountMinor: 4500,
      currency: 'THB',
      waitDays: 7,
      today: '2026-10-02',
    );
  }

  /// Two due: Home asks about the first, with one more waiting.
  Future<void> twoDue(TestApp app) async {
    await app.journal.addWant(
      name: 'Noise-cancelling headphones for the bus',
      amountMinor: 249000,
      currency: app.currency,
      waitDays: 1,
      today: '2026-09-30',
    );
    await app.journal.addWant(
      name: 'A red bike',
      currency: app.currency,
      waitDays: 1,
      today: '2026-10-01',
    );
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
    testWidgets('WL1 the wait list, empty ($c)', (tester) async {
      await open(tester, c, location: '/me/wants');
      await settle(tester, byId('wants-empty'));
      await shot(tester, c, screen: 'wants', state: 'empty', id: 'WL1');
    });

    testWidgets('WL2 the wait list: due today, tomorrow, in a week ($c)', (
      tester,
    ) async {
      await open(tester, c, location: '/me/wants', seed: three);
      await settle(tester, find.text('Desk lamp'));
      await shot(
        tester,
        c,
        screen: 'wants',
        state: 'three',
        id: 'WL2',
        scrollable: listIn('wants-screen'),
      );
    });

    testWidgets('WL3 "Add something", a name typed ($c)', (tester) async {
      await open(tester, c, location: '/me/wants');
      await settle(tester, byId('wants-add'));
      await tester.tapId('wants-add');
      await settle(tester, byId('want-sheet'));
      await tester.enterId('want-name', 'Desk lamp');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await shot(
        tester,
        c,
        screen: 'want-sheet',
        state: 'named',
        id: 'WL3',
        scrollable: listIn('want-sheet'),
      );
    });

    testWidgets("WL4 Home's card: a due want, one more waiting ($c)", (
      tester,
    ) async {
      await open(tester, c, seed: twoDue);
      await settle(tester, byId('home-week'));
      await tester.revealId('home-want');
      await tester.ensureVisible(byId('home-want'));
      await tester.pumpAndSettle();
      if (c.width == 360 && c.textScale == 1) {
        // Room for both: the answers side by side, "Let it go" first; the
        // two links on one row, "Ask me tomorrow" at the card's end.
        final letGo = tester.getRect(byId('home-want-let-go'));
        final yes = tester.getRect(byId('home-want-yes'));
        expect(letGo.right, lessThanOrEqualTo(yes.left));
        expect(letGo.top, moreOrLessEquals(yes.top));
        final more = tester.getRect(byId('home-want-more'));
        final later = tester.getRect(byId('home-want-later'));
        expect(more.center.dy, moreOrLessEquals(later.center.dy, epsilon: 1));
        expect(more.right, lessThanOrEqualTo(later.left));
        expect(later.right, moreOrLessEquals(yes.right, epsilon: 1));
      }
      await shot(tester, c, screen: 'home', state: 'want', id: 'WL4');
    });
  }

  for (final c in layoutCases.where((c) => c.takesGolden)) {
    testWidgets("WL4b Home's card in German, the longest words ($c)", (
      tester,
    ) async {
      final app = TestApp(
        shippedLocales: AppConfig.shippedLanguages,
        deviceLanguage: 'de',
        deviceCountry: 'DE',
        deviceLocaleName: 'de_DE',
        currency: 'EUR',
      );
      await open(tester, c, app: app, seed: twoDue);
      await settle(tester, byId('home-week'));
      await tester.revealId('home-want');
      await tester.ensureVisible(byId('home-want'));
      await tester.pumpAndSettle();
      await shot(tester, c, screen: 'home', state: 'want-de', id: 'WL4b');
    });

    testWidgets("WL5 Summary: what was let go, a line of its own ($c)", (
      tester,
    ) async {
      await open(
        tester,
        c,
        location: '/summary',
        seed: (app) async {
          await app.journal.addEntry(
            type: EntryType.spent,
            amountMinor: 32000,
            currency: 'THB',
            localDate: '2026-10-01',
            category: SpendCategory.food,
          );
          final w = await app.journal.addWant(
            name: 'Boots',
            amountMinor: 120000,
            currency: 'THB',
            waitDays: 1,
            today: '2026-09-30',
          );
          await app.journal.letWantGo(w.id, today: '2026-10-01');
        },
      );
      await settle(tester, byId('sum-let-go'));
      await shot(
        tester,
        c,
        screen: 'summary',
        state: 'let-go',
        id: 'WL5',
        always: true,
      );
    });

    testWidgets("WL6 the monthly letter: what was let go ($c)", (
      tester,
    ) async {
      final app = TestApp(
        // 08:30 on 2 November in Bangkok: October's letter.
        clock: MovableClock(DateTime.utc(2026, 11, 2, 1, 30)),
        letters: true,
      );
      await open(
        tester,
        c,
        app: app,
        seed: (app) async {
          await app.journal.addEntry(
            type: EntryType.spent,
            amountMinor: 1000,
            currency: 'THB',
            localDate: '2026-10-10',
            category: SpendCategory.food,
          );
          final w = await app.journal.addWant(
            name: 'Boots',
            amountMinor: 50000,
            currency: 'THB',
            waitDays: 1,
            today: '2026-10-12',
          );
          await app.journal.letWantGo(w.id, today: '2026-10-14');
        },
      );
      await settle(tester, byId('home-week'));
      await tester.revealId('home-letter-let-go');
      await tester.ensureVisible(byId('home-letter-let-go'));
      await tester.pumpAndSettle();
      await shot(
        tester,
        c,
        screen: 'home',
        state: 'letter-let-go',
        id: 'WL6',
        always: true,
      );
    });
  }
}
