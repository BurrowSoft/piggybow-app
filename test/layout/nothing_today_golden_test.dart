@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

/// Feature 27, Nothing today: Home at 19:00 on a Friday with nothing noted
/// today, the This week card in the middle of the screen with "You noted 2
/// days this week" and the Nothing today button; then, tapped, the pig's
/// no-spend line. Every layout case; the goldens at 320 dp ×2, light and
/// dark.
void main() {
  setUpAll(loadAppFonts);

  Future<TestApp> open(WidgetTester tester, LayoutCase c) async {
    setLayout(tester, c);
    final app = TestApp(
      currency: 'USD',
      clock: Clock(fixed: DateTime.parse('2026-10-02T19:00:00+07:00')),
    )..prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() async {
      await app.journal.answerReminderOffer();
      await app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 1250,
        currency: 'USD',
        localDate: '2026-09-28',
        category: SpendCategory.food,
        feeling: Feeling.worthIt,
      );
      await app.journal.addEntry(
        type: EntryType.saved,
        amountMinor: 5000,
        currency: 'USD',
        localDate: '2026-09-30',
      );
    });
    await app.pump(tester);
    for (var i = 0; i < 40 && byId('home-pig-line').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    return app;
  }

  Finder homeList() => find
      .descendant(of: byId('home-screen'), matching: find.byType(Scrollable))
      .first;

  for (final c in layoutCases) {
    testWidgets('NT1 the week card with Nothing today ($c)', (tester) async {
      await open(tester, c);
      await tester.scrollUntilVisible(
        byId('home-week-nothing'),
        200,
        scrollable: homeList(),
      );
      await Scrollable.ensureVisible(
        tester.element(byId('home-week')),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      expect(find.text('Nothing today'), findsOneWidget);
      expect(find.text('You noted 2 days this week'), findsOneWidget);
      await expectSoundLayout(tester, reason: 'NT1');
      if (c.takesGolden) {
        await expectLayoutGolden(
          tester,
          c,
          screen: 'home',
          state: 'nothing-today',
          stateId: 'NT1',
        );
      }
    });

    testWidgets('NT3 "Noted" with Undo under it, as every message with a '
        'button (F-UNDO-1) ($c)', (tester) async {
      await open(tester, c);
      await tester.scrollUntilVisible(
        byId('home-week-nothing'),
        200,
        scrollable: homeList(),
      );
      await tester.pumpAndSettle();
      await tester.tapId('home-week-nothing');
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      expect(find.text('Noted: a no-spend day.'), findsOneWidget);
      await expectSoundLayout(tester, reason: 'NT3');
      if (c.takesGolden) {
        await expectLayoutGolden(
          tester,
          c,
          screen: 'home',
          state: 'nothing-today-noted',
          stateId: 'NT3',
        );
      }
    });

    testWidgets('NT2 the no-spend day: the pig\'s line ($c)', (tester) async {
      await open(tester, c);
      await tester.tapId('home-week-nothing');
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      // Past the snackbar's time; then the pig at the top.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      tester.state<ScrollableState>(homeList()).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('A no-spend day. Nice and calm.'), findsOneWidget);
      expect(byId('home-week-nothing'), findsNothing);
      await expectSoundLayout(tester, reason: 'NT2');
    });
  }
}
