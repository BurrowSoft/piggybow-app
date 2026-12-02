// Goldens: Me → Language (feature 33), for PB UX & PM's look: Me with the
// Language row (ML1), the picker (ML2), and the picker with Deutsch chosen,
// the app then in German (ML3), at 360 dp ×1 and 320 dp ×2, light and dark;
// and Home with Deutsch chosen on an English phone (ML4: German words, the
// phone's money), at 320 dp ×2. Every state's layout is checked in every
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

  /// The cases with goldens here: 360 dp ×1 too, beside the usual 320 ×2.
  bool shoots(LayoutCase c) =>
      c.takesGolden || (c.width == 360 && c.textScale == 1);

  /// An English phone in Thailand, with [chosen] in Me → Language.
  Future<TestApp> open(
    WidgetTester tester,
    LayoutCase c, {
    String? chosen,
  }) async {
    setLayout(tester, c);
    final app = TestApp(
      shippedLocales: AppConfig.shippedLanguages,
      chosenLocale: chosen,
    )..prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    return app;
  }

  Future<void> openMe(WidgetTester tester, TestApp app) async {
    await app.pump(tester, location: '/me');
    await settle(tester, byId('me-happy'));
  }

  /// The picker open, its rows as goldens (its top, and its end if it
  /// scrolls).
  Future<void> picker(
    WidgetTester tester,
    LayoutCase c,
    String state,
    String id,
  ) async {
    await tester.tapId('me-language');
    await settle(tester, byId('language-sheet'));
    await expectSoundLayout(tester, reason: '$id $c');
    if (shoots(c)) {
      await expectLayoutGoldens(
        tester,
        c,
        listIn('language-sheet'),
        screen: 'me-language',
        state: state,
        stateId: id,
      );
    }
  }

  for (final c in layoutCases) {
    testWidgets('ML1 Me, the Language row under Appearance ($c)', (
      tester,
    ) async {
      final app = await open(tester, c);
      await openMe(tester, app);
      // Me scrolled to Appearance: its header at the top. The list builds
      // lazily, so it scrolls there first.
      final header = find.text('Appearance');
      await tester.scrollUntilVisible(
        header,
        200,
        scrollable: listIn('me-screen'),
      );
      await Scrollable.ensureVisible(tester.element(header));
      await tester.pumpAndSettle();
      await tester.ensureVisible(byId('me-language'));
      await tester.pumpAndSettle();
      expect(find.text("Phone's language"), findsOneWidget);
      await expectSoundLayout(tester, reason: 'ML1 $c');
      if (shoots(c)) {
        await expectLayoutGolden(
          tester,
          c,
          screen: 'me',
          state: 'language-row',
          stateId: 'ML1',
        );
      }
    });

    testWidgets("ML2 the picker: the phone's language chosen ($c)", (
      tester,
    ) async {
      final app = await open(tester, c);
      await openMe(tester, app);
      await picker(tester, c, 'picker', 'ML2');
    });

    testWidgets('ML3 the picker with Deutsch chosen, in German ($c)', (
      tester,
    ) async {
      final app = await open(tester, c, chosen: 'de');
      await openMe(tester, app);
      await picker(tester, c, 'picker-de', 'ML3');
      expect(find.text('Sprache'), findsWidgets, reason: 'in German');
    });
  }

  for (final c in layoutCases.where((c) => c.takesGolden)) {
    testWidgets('ML4 Home with Deutsch chosen on an English phone: German '
        "words, the phone's money ($c)", (tester) async {
      final app = await open(tester, c, chosen: 'de');
      await tester.runAsync(() async {
        await app.journal.setPlanMinor(2000000);
        await app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: 123450,
          currency: app.currency,
          localDate: '2026-10-02',
          category: SpendCategory.groceries,
        );
      });
      await app.pump(tester);
      await settle(tester, byId('home-screen'));
      expect(
        Localizations.localeOf(tester.element(byId('home-screen'))),
        const Locale('de'),
      );
      // The week card, in the phone's format (en_US): a comma between the
      // thousands. The list builds lazily, so it scrolls there first.
      final spent = find.textContaining('1,234');
      await tester.scrollUntilVisible(
        spent,
        200,
        scrollable: listIn('home-screen'),
      );
      expect(spent, findsWidgets);
      await expectSoundLayout(tester, reason: 'ML4 $c');
      await expectLayoutGoldens(
        tester,
        c,
        listIn('home-screen'),
        screen: 'home',
        state: 'chosen-de',
        stateId: 'ML4',
      );
    });
  }
}
