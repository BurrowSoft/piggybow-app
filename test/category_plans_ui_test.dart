import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';

import 'helpers.dart';

/// Category plans' screens (feature 37): Me → Money → Category plans, a
/// row per category the Add sheet offers, a plan set, changed and removed
/// in a dialog; and Summary's current month, a "Monthly plans" card in the
/// plan slot. Under a plan it shows the amounts; at or past it, "Plan
/// reached", never an amount past it, and the bar always the accent.
/// (Tests run on Friday 2 October 2026.)
void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final food = SpendCategory.food.label(en);
  final transport = SpendCategory.transport.label(en);

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Future<TestApp> open(
    WidgetTester tester, {
    String location = '/',
    Future<void> Function(TestApp app)? seed,
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final app = TestApp(currency: 'USD', clock: testClock);
    await tester.runAsync(app.openJournal);
    if (seed != null) await tester.runAsync(() => seed(app));
    await app.pump(tester, location: location);
    await tester.pumpAndSettle();
    return app;
  }

  Finder textIn(String id, String text) =>
      find.descendant(of: byId(id), matching: find.text(text));

  Future<void> spend(TestApp app, SpendCategory c, int minor, String day) =>
      app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: minor,
        currency: 'USD',
        localDate: day,
        category: c,
      );

  /// Summary's month view, this month.
  Future<void> thisMonth(WidgetTester tester) async {
    await tester.tapId('tab-summary');
    await settle(tester, byId('sum-period-label'));
    await tester.tapId('sum-month');
    await tester.pumpAndSettle();
  }

  testWidgets('Me → Money → Category plans: each category the Add sheet '
      'offers, "No plan"; a plan set, changed and removed in the dialog', (
    tester,
  ) async {
    final app = await open(
      tester,
      location: '/me',
      seed: (app) => app.journal.setBuiltInHidden(SpendCategory.fun, true),
    );
    await settle(tester, byId('me-happy'));
    await tester.revealId('me-category-plans');
    expect(textIn('me-category-plans', en.catPlansMeRow), findsOneWidget);
    expect(textIn('me-category-plans', en.catPlansMeRowSub(0)), findsOneWidget);
    expect(en.catPlansMeRowSub(0), 'Not set');
    await tester.tapId('me-category-plans');
    await settle(tester, byId('category-plans-screen'));
    expect(textIn('category-plans-intro', en.catPlansIntro), findsOneWidget);
    for (final c in [SpendCategory.food, SpendCategory.transport]) {
      await tester.revealId('category-plan-${c.id}');
      expect(textIn('category-plan-${c.id}', c.label(en)), findsOneWidget);
      expect(textIn('category-plan-${c.id}', en.catPlansNone), findsOneWidget);
    }
    expect(byId('category-plan-fun'), findsNothing, reason: 'hidden');

    await tester.revealId('category-plan-food');
    await tester.tapId('category-plan-food');
    await tester.pumpAndSettle();
    expect(find.text(en.catPlanDialogTitle(food)), findsOneWidget);
    expect(en.catPlanDialogTitle(food), 'Monthly plan for Food & drinks');
    expect(byId('category-plan-remove'), findsNothing, reason: 'none yet');
    await tester.tapId('category-plan-save');
    await tester.pumpAndSettle();
    expect(find.text(en.catPlanNeeded), findsOneWidget);
    await tester.enterId('category-plan-amount', '3000');
    await tester.tapId('category-plan-save');
    await tester.pumpAndSettle();
    expect(await tester.runAsync(app.journal.categoryPlans), {'food': 300000});
    expect(textIn('category-plan-food', r'$3,000.00'), findsOneWidget);

    await tester.tapId('category-plan-food');
    await tester.pumpAndSettle();
    await tester.enterId('category-plan-amount', '2500');
    await tester.tapId('category-plan-save');
    await tester.pumpAndSettle();
    expect(textIn('category-plan-food', r'$2,500.00'), findsOneWidget);

    await tester.pageBack();
    await settle(tester, byId('me-category-plans'));
    await tester.revealId('me-category-plans');
    expect(textIn('me-category-plans', en.catPlansMeRowSub(1)), findsOneWidget);
    expect(en.catPlansMeRowSub(1), '1 category');

    await tester.tapId('me-category-plans');
    await settle(tester, byId('category-plans-screen'));
    await tester.revealId('category-plan-food');
    await tester.tapId('category-plan-food');
    await tester.pumpAndSettle();
    await tester.tapId('category-plan-remove');
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing, reason: 'no confirm');
    expect(await tester.runAsync(app.journal.categoryPlans), isEmpty);
    expect(textIn('category-plan-food', en.catPlansNone), findsOneWidget);
  });

  testWidgets("Me's count is the plans the page lists: a hidden "
      "category's plan stays stored but isn't counted", (tester) async {
    final app = await open(
      tester,
      location: '/me',
      seed: (app) async {
        await app.journal.setCategoryPlan('food', 300000);
        await app.journal.setCategoryPlan('fun', 50000);
        await app.journal.setBuiltInHidden(SpendCategory.fun, true);
      },
    );
    await settle(tester, byId('me-happy'));
    await tester.revealId('me-category-plans');
    expect(textIn('me-category-plans', en.catPlansMeRowSub(1)), findsOneWidget);
    expect(
      await tester.runAsync(app.journal.categoryPlans),
      {'food': 300000, 'fun': 50000},
      reason: 'still stored, for when Fun is shown again',
    );
    await tester.tapId('me-category-plans');
    await settle(tester, byId('category-plans-screen'));
    final listed = [
      for (final c in SpendCategory.values)
        if (find
            .descendant(
              of: byId('category-plan-${c.id}'),
              matching: find.textContaining(r'$'),
            )
            .evaluate()
            .isNotEmpty)
          c.id,
    ];
    expect(listed, ['food'], reason: 'the page lists one plan, as Me says');

    // Fun shown again: both count, both listed.
    await tester.runAsync(
      () => app.journal.setBuiltInHidden(SpendCategory.fun, false),
    );
    await tester.pumpAndSettle();
    await tester.pageBack();
    await settle(tester, byId('me-category-plans'));
    await tester.revealId('me-category-plans');
    // The un-hiding ran in real time: Me reloads in real time too.
    final two = textIn('me-category-plans', en.catPlansMeRowSub(2));
    for (var i = 0; i < 100 && two.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(two, findsOneWidget);
  });

  for (final (label, spentMinor, reached, value) in [
    ('half way', 150000, false, 0.5),
    ('exactly at the plan', 300000, true, 1.0),
    ('past the plan', 420000, true, 1.0),
  ]) {
    testWidgets('Summary, this month, $label: the Monthly plans card in the '
        'plan slot, its bar always the accent, no warning colour', (
      tester,
    ) async {
      await open(
        tester,
        seed: (app) async {
          await app.journal.setCategoryPlan('food', 300000);
          await app.journal.setCategoryPlan('transport', 120000);
          await spend(app, SpendCategory.food, spentMinor, '2026-10-01');
        },
      );
      await thisMonth(tester);
      await tester.revealId('sum-plans');
      expect(textIn('sum-plans', en.sumCatPlans), findsOneWidget);
      expect(
        tester.getTopLeft(byId('sum-plans')).dy,
        lessThan(tester.getTopLeft(byId('sum-by-category')).dy),
        reason: "in the plan slot, before By category",
      );
      expect(
        tester.getTopLeft(byId('sum-plans')).dy,
        greaterThan(tester.getTopLeft(byId('sum-spent')).dy),
        reason: 'after the totals',
      );
      expect(textIn('sum-plan-food', food), findsOneWidget);
      if (reached) {
        expect(textIn('sum-plan-food', en.sumCatPlanReached), findsOneWidget);
        expect(
          find.descendant(
            of: byId('sum-plan-food'),
            matching: find.textContaining(r'$'),
          ),
          findsNothing,
          reason: 'no amount past the plan, nor the plan',
        );
      } else {
        expect(
          textIn('sum-plan-food', en.sumCatPlanProgress(r'$1,500.00', r'$3,000.00')),
          findsOneWidget,
        );
      }
      // An untouched plan: nothing done or missed, just 0 of it.
      expect(
        textIn('sum-plan-transport', en.sumCatPlanProgress(r'$0.00', r'$1,200.00')),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(byId('sum-plan-food')).dy,
        lessThan(tester.getTopLeft(byId('sum-plan-transport')).dy),
        reason: "the categories' order, not amounts",
      );

      final scheme = Theme.of(tester.element(byId('sum-plans'))).colorScheme;
      final bar = tester.widget<LinearProgressIndicator>(
        find.descendant(
          of: byId('sum-plan-food'),
          matching: find.byType(LinearProgressIndicator),
        ),
      );
      expect(bar.value, value);
      expect(bar.color, scheme.primary, reason: 'the accent, never a warning');
      for (final text in tester.widgetList<RichText>(
        find.descendant(of: byId('sum-plans'), matching: find.byType(RichText)),
      )) {
        expect(text.text.style?.color, isNot(scheme.error));
      }
    });
  }

  testWidgets("a row reads as one: the category, then where it's at", (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(
      tester,
      seed: (app) async {
        await app.journal.setCategoryPlan('food', 300000);
        await app.journal.setCategoryPlan('transport', 120000);
        await spend(app, SpendCategory.transport, 130000, '2026-10-01');
      },
    );
    await thisMonth(tester);
    await tester.revealId('sum-plans');
    expect(
      tester.getSemantics(byId('sum-plan-food')).getSemanticsData().label,
      '$food\n${en.sumCatPlanProgress(r'$0.00', r'$3,000.00')}',
    );
    expect(
      tester.getSemantics(byId('sum-plan-transport')).getSemanticsData().label,
      '$transport\n${en.sumCatPlanReached}',
    );
    semantics.dispose();
  });

  testWidgets('no card in a week, on a past month, without plans, or for a '
      "hidden category's plan; a month with nothing noted yet still shows it",
      (tester) async {
    await open(
      tester,
      seed: (app) async {
        await app.journal.setCategoryPlan('food', 300000);
        await app.journal.setCategoryPlan('fun', 50000);
        await app.journal.setBuiltInHidden(SpendCategory.fun, true);
        await spend(app, SpendCategory.food, 1000, '2026-09-10');
      },
    );
    await tester.tapId('tab-summary');
    await settle(tester, byId('sum-period-label'));
    tester.expectScreen('summary-screen');
    expect(byId('sum-plans'), findsNothing, reason: 'the week view');
    await tester.tapId('sum-month');
    await tester.pumpAndSettle();
    // October has nothing noted yet: the plan is there all the same.
    await tester.revealId('sum-plans');
    expect(
      textIn('sum-plan-food', en.sumCatPlanProgress(r'$0.00', r'$3,000.00')),
      findsOneWidget,
    );
    expect(byId('sum-plan-fun'), findsNothing, reason: 'hidden');
    await tester.tapId('sum-prev');
    await tester.pumpAndSettle();
    expect(byId('sum-plans'), findsNothing, reason: 'September: a past month');
  });

  testWidgets('without plans, no card', (tester) async {
    await open(
      tester,
      seed: (app) => spend(app, SpendCategory.food, 1000, '2026-10-01'),
    );
    await thisMonth(tester);
    expect(byId('sum-by-category'), findsOneWidget);
    expect(byId('sum-plans'), findsNothing);
  });

  test('the strings say it calmly', () {
    expect(en.sumCatPlanReached, 'Plan reached');
    expect(en.sumCatPlanProgress(r'$0.00', r'$3,000.00'), r'$0.00 of $3,000.00');
    expect(en.catPlansMeRowSub(3), '3 categories');
  });
}
