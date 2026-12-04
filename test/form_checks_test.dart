import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/router.dart';

import 'helpers.dart';

/// What the forms refuse, with the line that says why:
/// - the goal form (setup's "Saving for something?" and the goal editor):
///   "Already saved" above the goal amount, which would make a goal reached,
///   and read-only, the moment it's saved; the same amount is fine;
/// - a plan's amount (the weekly plan in setup and in Me, a category's
///   monthly plan): 0, or a minus sign in front (a number keypad's "-"),
///   asks for a plan above 0; nothing typed, or other text the field can't
///   read, keeps the field's own line.
/// The lines are matched as the person reads them (English).
void main() {
  const aboveTarget = "That's more than the goal amount.";
  const aboveZero = 'Enter a plan above 0.';

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Future<TestApp> open(
    WidgetTester tester, {
    required String location,
    required Finder until,
    bool onboarded = true,
    Future<void> Function(TestApp)? seed,
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final app = TestApp(onboarded: onboarded);
    await tester.runAsync(app.openJournal);
    if (seed != null) await tester.runAsync(() => seed(app));
    await app.pump(tester, location: location);
    await settle(tester, until);
    return app;
  }

  Finder under(String id, String text) =>
      find.descendant(of: byId(id), matching: find.text(text));

  group('the goal form: "Already saved" no more than the goal amount', () {
    testWidgets('a new goal: refused above it, under its field; the same '
        'amount is saved', (tester) async {
      final app = await open(tester, location: '/', until: byId('home-week'));
      await tester.tapId('goal-create');
      await settle(tester, byId('goal-submit'));
      await tester.enterId('goal-name', 'Bike');
      await tester.enterId('goal-amount', '100');
      await tester.enterId('goal-start', '500');
      expect(under('goal-start', aboveTarget), findsOneWidget);
      await tester.tapId('goal-submit');
      await tester.pumpAndSettle();
      expect(byId('goal-submit'), findsOneWidget, reason: 'still the form');
      expect(await tester.runAsync(app.journal.goals), isEmpty);

      await tester.enterId('goal-start', '100');
      expect(find.text(aboveTarget), findsNothing);
      await tester.tapId('goal-submit');
      await settle(tester, byId('goal-card'));
      // Saved, and so reached at once (not the active goal any more).
      final goals = (await tester.runAsync(app.journal.goals))!;
      expect(
        [for (final g in goals) (g.name, g.targetMinor, g.startMinor)],
        [('Bike', 10000, 10000)],
      );
    });

    testWidgets('setup ("Saving for something?"): the same', (tester) async {
      final app = await open(
        tester,
        location: OnboardingRoutes.goal,
        until: byId('onb-goal-start'),
        onboarded: false,
      );
      tester.expectScreen('onb-goal');
      await tester.enterId('goal-name', 'Bike');
      await tester.enterId('goal-amount', '100');
      await tester.enterId('goal-start', '500');
      expect(under('goal-start', aboveTarget), findsOneWidget);
      await tester.tapId('onb-goal-start');
      await tester.pumpAndSettle();
      tester.expectScreen('onb-goal');
      expect(await tester.runAsync(app.journal.goals), isEmpty);
    });

    testWidgets('the editor: a goal amount lowered below what was already '
        'saved is refused; the goal stays as it was', (tester) async {
      final stamp = DateTime.utc(2026, 9, 20);
      final app = await open(
        tester,
        location: GoalRoutes.edit('g1'),
        until: byId('goal-submit'),
        seed: (app) => app.journal.putGoal(
          Goal(
            id: 'g1',
            name: 'Bike',
            targetMinor: 100000,
            startMinor: 20000,
            createdAt: stamp,
            updatedAt: stamp,
          ),
        ),
      );
      await tester.enterId('goal-amount', '150');
      expect(under('goal-start', aboveTarget), findsOneWidget);
      await tester.tapId('goal-submit');
      await tester.pumpAndSettle();
      expect(byId('goal-submit'), findsOneWidget, reason: 'still the form');
      final goal = (await tester.runAsync(() => app.journal.goal('g1')))!;
      expect((goal.targetMinor, goal.startMinor), (100000, 20000));
    });
  });

  group('a plan: above 0', () {
    // What's typed, and the line it gets: 0 or a minus sign asks for a plan
    // above 0; nothing, or text that isn't an amount, keeps the field's own.
    List<(String, String)> cases(String own) => [
      ('0', aboveZero),
      ('-506', aboveZero),
      ('', own),
      ('1.2.3', own),
    ];

    testWidgets("setup's weekly plan", (tester) async {
      await open(
        tester,
        location: OnboardingRoutes.welcome,
        until: byId('onb-start'),
        onboarded: false,
      );
      await tester.tapId('onb-start');
      await tester.pumpAndSettle();
      tester.expectScreen('onb-happy');
      await tester.tapId('onb-pick-plan');
      for (final (typed, line) in cases('Enter your weekly plan.')) {
        await tester.enterId('onb-plan', typed);
        await tester.tapId('onb-continue');
        await tester.pumpAndSettle();
        expect(find.text(line), findsOneWidget, reason: '"$typed"');
        tester.expectScreen('onb-happy');
      }
    });

    testWidgets("Me's Weekly spending plan", (tester) async {
      final app = await open(tester, location: '/me', until: byId('me-happy'));
      await tester.tapId('me-plan');
      await tester.pumpAndSettle();
      for (final (typed, line) in cases('Enter your weekly plan.')) {
        await tester.enterId('me-plan-amount', typed);
        await tester.tapId('me-plan-save');
        await tester.pumpAndSettle();
        expect(find.text(line), findsOneWidget, reason: '"$typed"');
      }
      expect(await tester.runAsync(app.journal.planMinor), isNull);
    });

    testWidgets("a category's monthly plan", (tester) async {
      final app = await open(tester, location: '/me', until: byId('me-happy'));
      await tester.revealId('me-category-plans');
      await tester.tapId('me-category-plans');
      await settle(tester, byId('category-plans-screen'));
      await tester.revealId('category-plan-food');
      await tester.tapId('category-plan-food');
      await tester.pumpAndSettle();
      for (final (typed, line) in cases('Enter an amount.')) {
        await tester.enterId('category-plan-amount', typed);
        await tester.tapId('category-plan-save');
        await tester.pumpAndSettle();
        expect(find.text(line), findsOneWidget, reason: '"$typed"');
      }
      expect(await tester.runAsync(app.journal.categoryPlans), isEmpty);
    });
  });
}
