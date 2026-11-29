@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/features/pig/pig_view.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/pig/milestones.dart';
import 'package:piggybow/pig/pig_mood.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

/// Feature 31, a gentle milestone: Home just after the 10th note, added
/// with its + (the "Added" snackbar gone): the delighted pig and its line.
/// Every layout case, the golden at 320 dp ×2, light and dark; and every
/// milestone's line, laid out in every case.
void main() {
  setUpAll(loadAppFonts);

  Future<TestApp> open(WidgetTester tester, LayoutCase c) async {
    setLayout(tester, c);
    final app = TestApp(currency: 'USD')..prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() async {
      await app.journal.answerReminderOffer();
      for (var i = 0; i < 9; i++) {
        await app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: 450 + 100 * i,
          currency: 'USD',
          localDate: '2026-09-${10 + i}',
          category: SpendCategory.food,
          feeling: Feeling.worthIt,
        );
      }
    });
    await app.pump(tester);
    for (var i = 0; i < 40 && byId('home-pig-line').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    return app;
  }

  for (final c in layoutCases) {
    testWidgets('GM1 Home after the 10th note ($c)', (tester) async {
      await open(tester, c);
      await tester.tapId('home-add');
      await tester.enterId('add-amount', '12');
      await tester.tapId('add-cat-food');
      await tester.tapId('add-submit');
      // Past "Added"; the pig at the top.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: byId('home-screen'),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
      expect(
        find.text("Your 10th note! You're getting the hang of it."),
        findsOneWidget,
      );
      expect(
        tester.widget<PigView>(find.byType(PigView)).mood,
        PigMood.delighted,
      );
      await expectSoundLayout(tester, reason: 'GM1');
      if (c.takesGolden) {
        await expectLayoutGolden(
          tester,
          c,
          screen: 'home',
          state: 'milestone',
          stateId: 'GM1',
        );
      }
    });

    testWidgets("GM2 every milestone's line ($c)", (tester) async {
      final app = await open(tester, c);
      for (final m in Milestone.values) {
        app.services.lastMilestone.value = m;
        await tester.pumpAndSettle();
        await expectSoundLayout(tester, reason: 'GM2 ${m.id}');
      }
    });
  }
}
