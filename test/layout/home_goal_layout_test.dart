// Goldens at 320 dp ×2 (decision 44), named by the ids of PB Mobile
// Tester's PR 3 list: Home on the first day (H1, the contract's C1) and
// full (H2) and after reaching (H4); the goal form empty (G1), with its
// errors (G2) and filled (G3); the goal detail at 0 % (D1), 32 % (D2) and
// reached (D3); the End goal dialog (E1) and the celebration (X1).
@Tags(['golden'])
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:piggybow/core/button_pair.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/money/money.dart';
import 'package:piggybow/pig/pig_mood.dart' show PigReaction;
import 'package:piggybow/router.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import '../helpers/no_error_colour.dart';
import 'home_offer.dart';
import 'layout_matrix.dart';
import 'stress.dart';

/// Home and the goal screens in every layout case (plan §0.3, decision 43):
/// Home on the first day and full (a plan, the reminder offer, a goal with a
/// 40-character name and the largest target), Home after a goal was reached
/// (the longest bubble), the longest after-Add reaction, the plan bar over
/// the plan; the goal form with its errors and with the keyboard up, the
/// goal detail, a reached goal's read-only detail, the End goal dialog, and
/// the celebration.
void main() {
  setUpAll(loadAppFonts);
  String usd(int minor) => formatMoney(minor, 'USD', 'en_US');
  final t = DateTime.utc(2026, 9, 20);

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Future<TestApp> open(
    WidgetTester tester,
    LayoutCase c, {
    Future<void> Function(TestApp)? seed,
  }) async {
    setLayout(tester, c);
    final app = TestApp(currency: 'USD')..prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    if (seed != null) await tester.runAsync(() => seed(app));
    await app.pump(tester);
    await settle(tester, byId('home-pig-line'));
    return app;
  }

  /// The checks on the whole of [list]'s screen, scrolled top to bottom;
  /// the colour check on each of [amounts] wherever it's on screen.
  Future<void> checkScrolled(
    WidgetTester tester,
    Finder list,
    String state, {
    List<String> amounts = const [],
  }) async {
    final position = tester.state<ScrollableState>(list).position;
    position.jumpTo(0);
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      final at = '$state at ${position.pixels.round()}';
      await expectSoundLayout(tester, reason: at);
      final shown = [
        for (final a in amounts)
          if (find.textContaining(a).evaluate().isNotEmpty) a,
      ];
      if (shown.isNotEmpty) {
        expectOnlyAllowedColours(
          tester,
          shown,
          extra: (t) => {t.colorScheme.primary},
          reason: at,
        );
      }
      if (position.pixels >= position.maxScrollExtent) break;
      position.jumpTo(
        (position.pixels + position.viewportDimension * 0.7).clamp(
          0.0,
          position.maxScrollExtent,
        ),
      );
      await tester.pump();
    }
  }

  Finder listIn(String screenId) => find
      .descendant(of: byId(screenId), matching: find.byType(Scrollable))
      .first;

  /// Scrolls Home's list back to [target] and centres it, for a golden of
  /// something that neither the top nor the end shows.
  Future<void> centreForGolden(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      -200,
      scrollable: listIn('home-screen'),
    );
    await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
    await tester.pumpAndSettle();
  }

  Goal longGoal({int target = amountMax, int start = 0}) => Goal(
    id: 'g1',
    name: goal40,
    targetMinor: target,
    startMinor: start,
    createdAt: t,
    updatedAt: t,
  );

  Future<void> fullWeek(TestApp app) async {
    await app.journal.putGoal(longGoal(start: 250000));
    await app.journal.setPlanMinor(200000);
    await app.journal.addEntry(
      type: EntryType.spent,
      amountMinor: 123456,
      currency: 'USD',
      localDate: '2026-09-29',
      category: SpendCategory.fun,
      feeling: Feeling.worthIt,
      note: note80,
    );
    await app.journal.addEntry(
      type: EntryType.spent,
      amountMinor: 4550,
      currency: 'USD',
      localDate: '2026-10-01',
      category: SpendCategory.food,
      feeling: Feeling.worthIt,
    );
    await app.journal.addEntry(
      type: EntryType.saved,
      amountMinor: 99999,
      currency: 'USD',
      localDate: '2026-10-02',
    );
  }

  /// A goal with a 40-character name and nothing saved yet (D1).
  Future<void> emptyGoal(TestApp app) =>
      app.journal.putGoal(longGoal(target: 100000));

  /// The goal at 32 %: five saves, one with the 80-character note (D2 of
  /// PB Mobile Tester's PR 3 list, PB UX & PM's 32 %): $320.00 of $1,000.00.
  Future<void> fiveSaves(TestApp app) async {
    await emptyGoal(app);
    for (final (day, amount, note) in [
      ('2026-09-27', 15000, note80),
      ('2026-09-28', 8000, ''),
      ('2026-09-29', 5000, ''),
      ('2026-09-30', 2500, ''),
      ('2026-10-01', 1500, ''),
    ]) {
      await app.journal.addEntry(
        type: EntryType.saved,
        amountMinor: amount,
        currency: 'USD',
        localDate: day,
        note: note,
      );
    }
  }

  /// A goal reached today and already celebrated: Home shows "Reached: …"
  /// and the pig's longest line, "You reached …!".
  Future<void> reachedToday(TestApp app) async {
    await app.journal.putGoal(longGoal(target: 1000));
    await app.journal.markCelebrated('g1');
    await app.journal.addEntry(
      type: EntryType.saved,
      amountMinor: 1000,
      currency: 'USD',
      localDate: '2026-10-02',
    );
  }

  final fullAmounts = [usd(123456 + 4550), usd(99999 + 250000), usd(amountMax)];

  for (final c in layoutCases) {
    testWidgets('H1 Home on the first day ($c)', (tester) async {
      await open(tester, c);
      expect(find.text('Start a savings goal'), findsOneWidget);
      await checkScrolled(tester, listIn('home-screen'), 'H1');
      if (c.takesGolden) {
        await expectLayoutGoldens(
          tester,
          c,
          listIn('home-screen'),
          screen: 'home',
          state: 'first-day',
          stateId: 'H1',
        );
      }
    });

    testWidgets(
      'H2 Home full: a plan, the offer, a long goal, large amounts ($c)',
      (tester) async {
        await open(tester, c, seed: fullWeek);
        expect(byId('home-reminder-yes'), findsOneWidget);
        expectOfferAtRest(tester, c, 'H2');
        // Home with the offer at the default size, at rest: what most see
        // after their first spend.
        if (c.width == 360 && c.textScale == 1) {
          await expectLayoutGolden(
            tester,
            c,
            screen: 'home',
            state: 'offer-rest',
            stateId: 'H2',
          );
        }
        // The offer's buttons (decision 57): one line at the end when both
        // fit, else full width, the yes on top and No thanks 8 dp under it.
        final pair = tester.renderObject<RenderButtonRow>(
          find.byType(ButtonPair),
        );
        final yes = tester.getRect(byId('home-reminder-yes'));
        final no = tester.getRect(byId('home-reminder-no'));
        final line = tester.getRect(find.byType(ButtonPair));
        if (pair.stacked) {
          expect(yes.width, moreOrLessEquals(line.width), reason: 'H2 yes');
          expect(no.width, moreOrLessEquals(line.width), reason: 'H2 no');
          expect(no.top, moreOrLessEquals(yes.bottom + 8), reason: 'H2 gap');
        } else {
          expect(yes.right, moreOrLessEquals(line.right), reason: 'H2 end');
          expect(no.right + 8, moreOrLessEquals(yes.left), reason: 'H2 row');
          expect(no.center.dy, moreOrLessEquals(yes.center.dy));
        }
        if (c.width == 320 && c.textScale == 2) {
          expect(pair.stacked, isTrue, reason: 'H2 at 320 ×2: no room');
        }
        await checkScrolled(
          tester,
          listIn('home-screen'),
          'H2',
          amounts: fullAmounts,
        );
        // At the end of the list the last row clears the +.
        expect(
          tester.getRect(byId('home-idea-another')).bottom,
          lessThanOrEqualTo(tester.getRect(byId('home-add')).top),
          reason: 'H2: the last row above the +',
        );
        if (c.takesGolden) {
          await expectLayoutGoldens(
            tester,
            c,
            listIn('home-screen'),
            screen: 'home',
            state: 'full',
            stateId: 'H2',
          );
          // The offer's buttons in view (decision 57): neither the top nor
          // the end shows them.
          await centreForGolden(tester, find.byType(ButtonPair));
          await expectLayoutGolden(
            tester,
            c,
            screen: 'home',
            state: 'full-offer',
            stateId: 'H2',
          );
        }
      },
    );

    testWidgets(
      'H4/H5 Home after a goal was reached: "Reached:" and the longest line ($c)',
      (tester) async {
        await open(tester, c, seed: reachedToday);
        expect(find.text('You reached $goal40!'), findsOneWidget);
        await checkScrolled(tester, listIn('home-screen'), 'H4');
        // Under the empty goal card: scrolled back to, then checked.
        await tester.scrollUntilVisible(
          find.text('Reached: $goal40'),
          -200,
          scrollable: listIn('home-screen'),
        );
        expect(find.text('Reached: $goal40'), findsOneWidget);
        expect(
          tester.getRect(byId('goal-card-reached')).top,
          greaterThanOrEqualTo(tester.getRect(byId('goal-create')).bottom),
          reason: 'H4: "Reached:" under Start a goal (decision 57)',
        );
        if (c.takesGolden) {
          // After reaching (R100): "Reached:" and "You reached …!" (H4).
          await expectLayoutGoldens(
            tester,
            c,
            listIn('home-screen'),
            screen: 'home',
            state: 'reached',
            stateId: 'H4',
          );
          // The empty goal card in view: "Reached:" under its button.
          await centreForGolden(tester, byId('goal-card-reached'));
          await expectLayoutGolden(
            tester,
            c,
            screen: 'home',
            state: 'reached-card',
            stateId: 'H4',
          );
        }
      },
    );

    testWidgets('H6 the longest after-Add reaction ($c)', (tester) async {
      final app = await open(tester, c);
      app.services.lastAdd.value = PigReaction.notSure;
      await tester.pumpAndSettle();
      expect(
        find.text('Noted. You can change how it felt anytime.'),
        findsOneWidget,
      );
      await checkScrolled(tester, listIn('home-screen'), 'H6');
    });

    testWidgets('H7 the plan bar at 150 %: simply full ($c)', (tester) async {
      await open(
        tester,
        c,
        seed: (app) async {
          await app.journal.setPlanMinor(1000);
          await app.journal.addEntry(
            type: EntryType.spent,
            amountMinor: 1500,
            currency: 'USD',
            localDate: '2026-10-01',
            category: SpendCategory.food,
          );
        },
      );
      await checkScrolled(tester, listIn('home-screen'), 'H7');
      // Back up to the week card: what's below it (yesterday's question for
      // this spend, today's idea) can leave it out of the built part of the
      // list at large text.
      await tester.scrollUntilVisible(
        byId('home-week'),
        -200,
        scrollable: listIn('home-screen'),
      );
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 1.0);
      expect(
        bar.color,
        Theme.of(tester.element(find.byType(LinearProgressIndicator)))
            .colorScheme
            .primary,
      );
    });

    testWidgets('G1 the goal form with its errors ($c)', (tester) async {
      await open(tester, c);
      await tester.tapId('goal-create');
      await settle(tester, byId('goal-submit'));
      if (c.takesGolden) {
        // The empty form (G1), before Create is tapped.
        await expectLayoutGoldens(
          tester,
          c,
          listIn('goal-edit-screen'),
          screen: 'goal-create',
          state: 'empty',
          stateId: 'G1',
        );
      }
      await tester.tapId('goal-submit');
      expect(find.text('Give your goal a name.'), findsOneWidget);
      await checkScrolled(tester, listIn('goal-edit-screen'), 'G1');
      // Create tapped with nothing filled: the name error (G2), also at
      // 360 dp and text ×1, the errors' colour at normal size.
      if (c.takesGolden || (c.width == 360 && c.textScale == 1)) {
        await expectLayoutGoldens(
          tester,
          c,
          listIn('goal-edit-screen'),
          screen: 'goal-create',
          state: 'errors',
          stateId: 'G2',
        );
      }
    });

    testWidgets(
      'G1b the goal form with the keyboard up: the field and the button in reach ($c)',
      (tester) async {
        await open(tester, c);
        await tester.tapId('goal-create');
        await settle(tester, byId('goal-submit'));
        tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
        await tester.pumpAndSettle();
        await checkScrolled(tester, listIn('goal-edit-screen'), 'G1b');
        final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
        await tester.ensureVisible(byId('goal-submit'));
        await tester.pumpAndSettle();
        expect(
          tester.getRect(byId('goal-submit')).bottom,
          lessThanOrEqualTo(screen.height - 300 + 0.5),
        );
      },
    );

    testWidgets('G2 the goal detail with its saves ($c)', (tester) async {
      await open(tester, c, seed: fiveSaves);
      await tester.tapId('goal-card');
      await settle(tester, byId('goal-add-savings'));
      await checkScrolled(
        tester,
        listIn('goal-screen'),
        'G2',
        amounts: [usd(100000), usd(32000)],
      );
      if (c.takesGolden) {
        await expectLayoutGoldens(
          tester,
          c,
          listIn('goal-screen'),
          screen: 'goal-detail',
          state: '32',
          stateId: 'D2',
        );
      }
    });

    testWidgets('D1 the goal detail at 0 %: no saves yet ($c)', (tester) async {
      await open(tester, c, seed: emptyGoal);
      await tester.tapId('goal-card');
      await settle(tester, byId('goal-add-savings'));
      await checkScrolled(
        tester,
        listIn('goal-screen'),
        'D1',
        amounts: [usd(100000)],
      );
      if (c.takesGolden) {
        await expectLayoutGoldens(
          tester,
          c,
          listIn('goal-screen'),
          screen: 'goal-detail',
          state: '0',
          stateId: 'D1',
        );
      }
    });

    testWidgets(
      'G-filled the goal form filled: a 40-character name, the largest target and already saved ($c)',
      (tester) async {
        await open(tester, c);
        await tester.tapId('goal-create');
        await settle(tester, byId('goal-submit'));
        await tester.enterId('goal-name', goal40);
        await tester.enterId('goal-amount', '9999999999.99');
        await tester.enterId('goal-start', '9999999999.99');
        await tester.pumpAndSettle();
        await checkScrolled(
          tester,
          listIn('goal-edit-screen'),
          'G-filled',
          amounts: [usd(amountMax)],
        );
        if (c.takesGolden) {
          await expectLayoutGoldens(
            tester,
            c,
            listIn('goal-edit-screen'),
            screen: 'goal-create',
            state: 'filled',
            stateId: 'G3',
          );
        }
      },
    );

    testWidgets("G4 a reached goal's detail is read-only ($c)", (tester) async {
      await open(tester, c, seed: reachedToday);
      // A reached goal has no card of its own (Home shows "Reached: …"):
      // its detail, by its route.
      unawaited(
        GoRouter.of(tester.element(byId('home-screen')))
            .push(GoalRoutes.detail('g1')),
      );
      await settle(tester, byId('goal-screen'));
      tester.expectScreen('goal-screen');
      expect(byId('goal-menu'), findsNothing, reason: 'no Edit or End');
      expect(byId('goal-add-savings'), findsNothing);
      await checkScrolled(tester, listIn('goal-screen'), 'G4');
      if (c.takesGolden) {
        // 100 %: the reached goal's read-only detail (D3).
        await expectLayoutGoldens(
          tester,
          c,
          listIn('goal-screen'),
          screen: 'goal-detail',
          state: 'reached',
          stateId: 'D3',
        );
      }
    });

    testWidgets('G5 the End goal dialog ($c)', (tester) async {
      await open(tester, c, seed: fullWeek);
      await tester.tapId('goal-card');
      await settle(tester, byId('goal-menu'));
      await tester.tapId('goal-menu');
      await tester.tapId('goal-end');
      expect(find.text('End this goal?'), findsOneWidget);
      await expectSoundLayout(tester, reason: 'G5');
      if (c.takesGolden) {
        await expectLayoutGolden(
          tester,
          c,
          screen: 'goal-end',
          state: 'dialog',
          stateId: 'E1',
        );
      }
    });

    testWidgets('G3 the celebration ($c)', (tester) async {
      await open(
        tester,
        c,
        seed: (app) async {
          await app.journal.putGoal(longGoal());
          await app.journal.addEntry(
            type: EntryType.saved,
            amountMinor: amountMax,
            currency: 'USD',
            localDate: '2026-10-01',
          );
        },
      );
      await settle(tester, byId('goal-done-screen'));
      await checkScrolled(
        tester,
        listIn('goal-done-screen'),
        'G3',
        amounts: [usd(amountMax)],
      );
      if (c.takesGolden) {
        await expectLayoutGoldens(
          tester,
          c,
          listIn('goal-done-screen'),
          screen: 'goal-done',
          state: 'celebration',
          stateId: 'X1',
        );
      }
    });
  }
}

