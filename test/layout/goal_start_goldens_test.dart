// Goldens in English and German: a goal made with money already saved,
// its detail with "Already saved" as the last of its saves (QG1, QG2), and
// its celebration naming what it has, more than its target (QG3, QG4).
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

/// In every layout case: Bike, 20 already saved at the start, then saves of
/// 30 and 80; to 1,000 (the detail) or to 100 (reached: the celebration).
void main() {
  setUpAll(loadAppFonts);

  Finder listIn(String screenId) => find
      .descendant(of: byId(screenId), matching: find.byType(Scrollable))
      .first;

  Future<void> open(
    WidgetTester tester,
    LayoutCase c, {
    required bool german,
    required int target,
  }) async {
    setLayout(tester, c);
    final app = german
        ? TestApp(
            shippedLocales: AppConfig.shippedLanguages,
            deviceLanguage: 'de',
            deviceCountry: 'DE',
            deviceLocaleName: 'de_DE',
            currency: 'EUR',
          )
        : TestApp(currency: 'USD');
    app.prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() async {
      final t = DateTime.utc(2026, 9, 20);
      await app.journal.putGoal(
        Goal(
          id: 'g1',
          name: german ? 'Fahrrad' : 'Bike',
          targetMinor: target,
          startMinor: 2000,
          createdAt: t,
          updatedAt: t,
        ),
      );
      for (final (day, amount) in [('2026-10-01', 3000), ('2026-10-02', 8000)]) {
        await app.journal.addEntry(
          type: EntryType.saved,
          amountMinor: amount,
          currency: german ? 'EUR' : 'USD',
          localDate: day,
        );
      }
    });
    await app.pump(tester);
    await tester.pumpAndSettle();
  }

  for (final c in layoutCases) {
    for (final german in [false, true]) {
      final lang = german ? 'German' : 'English';
      final suffix = german ? '-de' : '';
      testWidgets(
        '${german ? 'QG2' : 'QG1'} the goal detail: what was already saved, '
        'the last of its saves, in $lang ($c)',
        (tester) async {
          await open(tester, c, german: german, target: 100000);
          await tester.tapId('goal-card');
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            byId('goal-save-start'),
            120,
            scrollable: listIn('goal-screen'),
          );
          await tester.pumpAndSettle();
          expect(byId('goal-save-start'), findsOneWidget);
          await expectSoundLayout(tester, reason: 'QG detail');
          if (c.takesGolden) {
            await expectLayoutGoldens(
              tester,
              c,
              listIn('goal-screen'),
              screen: 'goal-detail',
              state: 'already-saved$suffix',
              stateId: german ? 'QG2' : 'QG1',
            );
          }
        },
      );

      testWidgets(
        '${german ? 'QG4' : 'QG3'} the celebration names what the goal has, '
        'more than its target, in $lang ($c)',
        (tester) async {
          // Reached and not yet celebrated: Home opens the celebration.
          await open(tester, c, german: german, target: 10000);
          for (var i = 0; i < 40 && byId('goal-done-screen').evaluate().isEmpty; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          await tester.pumpAndSettle();
          expect(byId('goal-done-screen'), findsOneWidget);
          await expectSoundLayout(tester, reason: 'QG celebration');
          if (c.takesGolden) {
            await expectLayoutGoldens(
              tester,
              c,
              listIn('goal-done-screen'),
              screen: 'goal-done',
              state: 'over-target$suffix',
              stateId: german ? 'QG4' : 'QG3',
            );
          }
        },
      );
    }
  }
}
