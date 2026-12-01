import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/core/services.dart' show JustAdded;
import 'package:piggybow/features/add/entry_sheet.dart';
import 'package:piggybow/features/pig/pig_view.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/pig/pig_mood.dart';

import 'helpers.dart';

/// Feature 7, the pig's face after a spend, on Home: a "Worth it" spend
/// added over Home brings the delighted face (one hop, none under reduce
/// motion) for 3 seconds, then the week's face; for the rest of the visit
/// the face never shows lower than it did just before an Add over Home. An
/// Add over another tab changes neither. The lines are as ever.
void main() {
  // Tests run on Friday 2 October 2026, 08:30 in Bangkok (helpers.dart):
  // this week is Monday 28 September to today.

  // Home's pig, the only one on screen. By type, not by its id: while the
  // Add sheet is still closing, its barrier keeps what's under it out of
  // the semantics tree.
  Finder pig() => find.byType(PigView);

  PigMood face(WidgetTester tester) => tester.widget<PigView>(pig()).mood;

  /// How high the pig is off its place, in dp (12 at the top of the hop).
  double lift(WidgetTester tester) => -tester
      .widget<Transform>(
        find.descendant(of: pig(), matching: find.byType(Transform)),
      )
      .transform
      .getTranslation()
      .y;

  Finder line(String text) =>
      find.descendant(of: byId('home-pig-line'), matching: find.text(text));

  /// A tall phone (all of Home built), the journal [seed]ed, Home up.
  Future<TestApp> openHome(
    WidgetTester tester, {
    Clock? clock,
    Future<void> Function(TestApp)? seed,
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final app = TestApp(clock: clock);
    await tester.runAsync(app.openJournal);
    if (seed != null) await tester.runAsync(() => seed(app));
    await app.pump(tester);
    for (var i = 0; i < 40 && byId('home-pig-line').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    return app;
  }

  Future<Entry> spend(TestApp app, String day, {Feeling? feeling}) =>
      app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 500,
        currency: 'THB',
        localDate: day,
        category: SpendCategory.food,
        feeling: feeling,
      );

  /// Picks the worth pick, with one spend that felt worth it and one that
  /// didn't really: the pick is met (1 ≥ 1), so the pig is happy.
  Future<void> worthMet(TestApp app) async {
    await app.journal.setPicks({HappyPick.worth});
    await spend(app, '2026-09-29', feeling: Feeling.worthIt);
    await spend(app, '2026-09-30', feeling: Feeling.notReally);
  }

  /// The Add sheet from [from] (Home's + unless said): a 50 baht spend in
  /// Food that felt [feeling] (an add-feel-… id's end), Add tapped and not
  /// yet pumped.
  Future<void> addSpend(
    WidgetTester tester, {
    String? feeling,
    String from = 'home-add',
  }) async {
    await tester.tapId(from);
    await tester.enterId('add-amount', '50');
    await tester.tapId('add-cat-food');
    if (feeling != null) await tester.tapId('add-feel-$feeling');
    await tester.tap(byId('add-submit'));
  }

  /// Pumps a frame at a time until the pig shows [mood] (the store answers
  /// within a frame or two).
  Future<void> untilFace(WidgetTester tester, PigMood mood) async {
    for (var i = 0; i < 40 && face(tester) != mood; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(face(tester), mood);
  }

  /// The highest the pig rises over [frames] frames of 50 ms.
  Future<double> highestLift(WidgetTester tester, int frames) async {
    var highest = lift(tester);
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (lift(tester) > highest) highest = lift(tester);
    }
    return highest;
  }

  testWidgets(
    '"Worth it" over Home: the delighted face, one hop, then the week\'s face '
    'at 3 s; TalkBack names the face shown',
    (tester) async {
      // Picks "save", a spend this week, no save: the week's face is calm.
      await openHome(tester, seed: (app) => spend(app, '2026-09-30'));
      expect(face(tester), PigMood.calm);

      await addSpend(tester, feeling: 'worth');
      await untilFace(tester, PigMood.delighted);
      expect(await highestLift(tester, 10), greaterThan(0), reason: 'it hops');
      // 0.7 s in, the sheet gone.
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester.getSemantics(byId('home-pig')),
        isSemantics(label: 'Your pig looks delighted.'),
      );
      // 2.7 s in: still delighted.
      await tester.pump(const Duration(milliseconds: 2000));
      expect(face(tester), PigMood.delighted, reason: 'within the 3 s');
      // 3.1 s in: the week's face, in one swap.
      await tester.pump(const Duration(milliseconds: 400));
      expect(face(tester), PigMood.calm);
      expect(lift(tester), closeTo(0, 1e-9), reason: 'no animation back');
      expect(
        tester.getSemantics(byId('home-pig')),
        isSemantics(label: 'Your pig looks calm.'),
      );
      expect(line('Worth it. Nice!'), findsOneWidget, reason: 'the line as ever');
      await tester.pumpAndSettle();
    },
  );

  testWidgets('reduce motion: the delighted face without the hop', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await openHome(tester, seed: (app) => spend(app, '2026-09-30'));
    await addSpend(tester, feeling: 'worth');
    await untilFace(tester, PigMood.delighted);
    expect(await highestLift(tester, 20), 0);
    expect(face(tester), PigMood.delighted);
    await tester.pump(const Duration(seconds: 3));
    expect(face(tester), PigMood.calm);
  });

  testWidgets(
    'a "Not really" spend that leaves the worth pick unmet: the face never '
    'shows lower than before, until the next visit',
    (tester) async {
      final app = await openHome(tester, seed: worthMet);
      expect(face(tester), PigMood.happy);

      await addSpend(tester, feeling: 'not-really');
      await tester.pumpAndSettle();
      // 1 worth it, 2 not really: the week is calm now.
      expect(line("Good to know. That's how we learn."), findsOneWidget);
      expect(face(tester), PigMood.happy);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(face(tester), PigMood.happy, reason: 'for the rest of the visit');

      // The app goes to the background (main.dart clears lastAdd): the next
      // visit shows the week as it is.
      app.services.lastAdd.value = null;
      await tester.pumpAndSettle();
      expect(face(tester), PigMood.calm);
      expect(
        tester.getSemantics(byId('home-pig')),
        isSemantics(label: 'Your pig looks calm.'),
      );
    },
  );

  group("the face before the Add, whichever comes first: Home's read of the "
      'new entry or the news of the Add', () {
    testWidgets('the read first', (tester) async {
      final app = await openHome(tester, seed: worthMet);
      final e = await tester.runAsync(() async {
        final e = await spend(app, '2026-10-02', feeling: Feeling.notReally);
        // Home's read of it is done; its frame isn't drawn yet.
        await Future<void>.delayed(const Duration(milliseconds: 100));
        return e;
      });
      // What the Add sheet does then.
      app.services.justAdded.value = JustAdded(
        entryId: e!.id,
        reaction: PigReaction.notReally,
      );
      app.services.lastAdd.value = PigReaction.notReally;
      await tester.pumpAndSettle();
      expect(face(tester), PigMood.happy);
      app.services.lastAdd.value = null;
      await tester.pumpAndSettle();
      expect(face(tester), PigMood.calm, reason: 'the week is unmet now');
    });

    testWidgets('the news first', (tester) async {
      final app = await openHome(tester, seed: worthMet);
      // The next entry's id (helpers.dart: entry-1, entry-2, …).
      app.services.justAdded.value = JustAdded(
        entryId: 'entry-3',
        reaction: PigReaction.notReally,
      );
      app.services.lastAdd.value = PigReaction.notReally;
      await tester.runAsync(() async {
        await spend(app, '2026-10-02', feeling: Feeling.notReally);
        // Home's read of it starts here, in real time: it has to finish here
        // too (work runAsync starts and leaves behind waits until the next
        // runAsync, and none comes).
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      expect(face(tester), PigMood.happy);
      app.services.lastAdd.value = null;
      await tester.pumpAndSettle();
      expect(face(tester), PigMood.calm, reason: 'the week is unmet now');
    });
  });

  testWidgets(
    "at night: the delighted face, then the week's face, never the night pig",
    (tester) async {
      await openHome(
        tester,
        clock: Clock(fixed: DateTime.parse('2026-10-02T23:00:00+07:00')),
        seed: (app) => spend(app, '2026-09-30'),
      );
      expect(face(tester), PigMood.sleepy);
      expect(line("It's getting late. I'll be here tomorrow."), findsOneWidget);

      await addSpend(tester, feeling: 'worth');
      await untilFace(tester, PigMood.delighted);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(
        face(tester),
        PigMood.calm,
        reason: "the week's face: the reaction wins the visit",
      );
      expect(line('Worth it. Nice!'), findsOneWidget);
    },
  );

  testWidgets(
    'a band reached in the last 24 h keeps its delighted face after the '
    'moment',
    (tester) async {
      await openHome(
        tester,
        seed: (app) async {
          final t = DateTime.utc(2026, 9, 20);
          await app.journal.putGoal(
            Goal(
              id: 'g1',
              name: 'Bike',
              targetMinor: 1000,
              createdAt: t,
              updatedAt: t,
            ),
          );
          // 30 %: band 1, stamped now.
          await app.journal.addEntry(
            type: EntryType.saved,
            amountMinor: 300,
            currency: 'THB',
            localDate: '2026-10-02',
          );
        },
      );
      expect(face(tester), PigMood.delighted);
      expect(line('Band 1 of 5 colored in!'), findsOneWidget);

      await addSpend(tester, feeling: 'worth');
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(face(tester), PigMood.delighted);
      expect(
        tester.getSemantics(byId('home-pig')),
        isSemantics(label: 'Your pig looks delighted.'),
      );
      expect(
        line('Worth it. Nice!'),
        findsOneWidget,
        reason: 'the lines as ever: after a spend, its reaction',
      );
    },
  );

  testWidgets('an Add from Timeline: no delighted moment, and no hold', (
    tester,
  ) async {
    await openHome(tester, seed: worthMet);
    expect(face(tester), PigMood.happy);

    await tester.tapId('tab-timeline');
    tester.expectScreen('timeline-screen');
    await addSpend(tester, feeling: 'not-really', from: 'tl-add');
    await tester.pumpAndSettle();
    await tester.tapId('tab-home');
    expect(face(tester), PigMood.calm, reason: '1 worth it, 2 not really');

    await tester.tapId('tab-timeline');
    await addSpend(tester, feeling: 'worth', from: 'tl-add');
    await tester.pumpAndSettle();
    await tester.tapId('tab-home');
    expect(
      face(tester),
      PigMood.happy,
      reason: '2 worth it, 2 not really: met again, and no moment',
    );
  });

  testWidgets("the shortcut's sheet opens over Home: the moment too", (
    tester,
  ) async {
    final app = await openHome(tester, seed: (app) => spend(app, '2026-09-30'));
    await tester.tapId('tab-me');
    tester.expectScreen('me-screen');
    app.launchActions.use();
    await tester.pumpAndSettle();
    expect(find.byType(EntrySheet), findsOneWidget);
    await tester.enterId('add-amount', '50');
    await tester.tapId('add-cat-food');
    await tester.tapId('add-feel-worth');
    await tester.tap(byId('add-submit'));
    await untilFace(tester, PigMood.delighted);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(face(tester), PigMood.calm);
  });
}
