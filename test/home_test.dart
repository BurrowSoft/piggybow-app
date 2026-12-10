import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/money/money.dart';
import 'package:piggybow/tips/tips.dart';

import 'helpers.dart';

/// Home (plan §3.2): the pig and its line, its reaction to an Add, the
/// reminder offer, the goal card, this week, today's idea, and the one-time
/// celebration of a goal reached. Every journal state is set up before the
/// app starts.
void main() {
  // Tests run on Friday 2 October 2026, 08:30 in Bangkok (helpers.dart);
  // this week is Monday 28 September to today.
  String money(int minor) => formatMoney(minor, 'THB', 'en_US');
  double luminance(Color c) {
    double ch(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
  }

  double contrast(Color a, Color b) {
    final la = luminance(a), lb = luminance(b);
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  final t = DateTime.utc(2026, 9, 20);
  Goal bike({int target = 100000}) => Goal(
    id: 'g1',
    name: 'Bike',
    targetMinor: target,
    createdAt: t,
    updatedAt: t,
  );

  /// Pumps until [f] finds something (the journal answers over a few frames).
  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// A few frames for the journal to answer and the screen to rebuild.
  Future<void> letJournalAnswer(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// A tall phone (360 × 1600 dp), so all of Home is built at once.
  void tallPhone(WidgetTester tester) {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
  }

  Future<TestApp> openHome(
    WidgetTester tester, {
    Future<void> Function(TestApp)? seed,
  }) async {
    tallPhone(tester);
    final app = TestApp();
    await tester.runAsync(app.openJournal);
    if (seed != null) await tester.runAsync(() => seed(app));
    await app.pump(tester);
    await settle(tester, byId('home-idea'));
    return app;
  }

  Future<void> spend(TestApp app, int minor, String day, {Feeling? feeling}) =>
      app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: minor,
        currency: 'THB',
        localDate: day,
        category: SpendCategory.food,
        feeling: feeling,
      );

  Future<void> save(TestApp app, int minor, String day) => app.journal.addEntry(
    type: EntryType.saved,
    amountMinor: minor,
    currency: 'THB',
    localDate: day,
  );

  Future<void> thisWeek(TestApp app) async {
    await spend(app, 1000, '2026-09-29', feeling: Feeling.worthIt);
    await spend(app, 500, '2026-09-30', feeling: Feeling.notSure);
    await save(app, 300, '2026-10-01');
    await spend(app, 9900, '2026-09-27'); // last week (a Sunday)
  }

  testWidgets(
    'the first day: the calm pig says how to start; no offer, no goal yet',
    (tester) async {
      await openHome(tester);
      expect(
        find.text('Hi! Tap Add to note your first spend or save.'),
        findsOneWidget,
      );
      // TalkBack: the pig by its mood, then its line under it (R2).
      expect(
        tester.getSemantics(byId('home-pig')),
        isSemantics(label: 'Your pig looks calm.', value: ''),
      );
      expect(
        tester.getRect(byId('home-pig')).bottom,
        lessThanOrEqualTo(tester.getRect(byId('home-pig-line')).top),
      );
      expect(
        byId('home-reminder-yes'),
        findsNothing,
        reason: 'not before the first entry',
      );
      expect(find.text('Start a savings goal'), findsOneWidget);
      expect(byId('goal-create'), findsOneWidget);
    },
  );

  testWidgets(
    'after an Add the pig answers it, until the app goes to the background',
    (tester) async {
      final app = await openHome(tester);
      await tester.tapId('home-add');
      await tester.enterId('add-amount', '50');
      await tester.tapId('add-cat-food');
      await tester.tapId('add-feel-worth');
      await tester.tapId('add-submit');
      await settle(tester, find.text('Worth it. Nice!'));
      expect(find.text('Worth it. Nice!'), findsOneWidget);
      app.services.lastAdd.value = null; // what main.dart does on hide
      await tester.pumpAndSettle();
      expect(find.text('Worth it. Nice!'), findsNothing);
    },
  );

  testWidgets(
    'the reminder offer after the first entry; No thanks answers it for good',
    (tester) async {
      final app = await openHome(
        tester,
        seed: (app) => spend(app, 5000, '2026-10-02'),
      );
      expect(find.text('A gentle nudge?'), findsOneWidget);
      // The time on one line: "PM" never breaks off from "8:00" (a
      // no-break space).
      expect(find.text('Remind me at 8:00\u00a0PM'), findsOneWidget);
      expectOfferFirst(tester);
      await tester.tapId('home-reminder-no');
      await letJournalAnswer(tester);
      expect(byId('home-reminder-yes'), findsNothing);
      expectPigFirst(tester);
      expect(await tester.runAsync(app.journal.reminderOfferAnswered), isTrue);
      expect(app.notifications.requests, 0, reason: 'No thanks asks nothing');
    },
  );

  testWidgets(
    '"Not today" puts the offer away until a later day; the third answers it',
    (tester) async {
      tallPhone(tester);
      // 09:00 on 2 October in Bangkok.
      final clock = MovableClock(DateTime.utc(2026, 10, 2, 2));
      final app = TestApp(clock: clock);
      await tester.runAsync(app.openJournal);
      await tester.runAsync(() => spend(app, 5000, '2026-10-02'));
      await app.pump(tester);
      await settle(tester, byId('home-idea'));

      // A journal change made in runAsync reloads Home on real time.
      Future<void> reload(String day) async {
        await tester.runAsync(() => spend(app, 100, day));
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pumpAndSettle();
      }

      Future<void> notToday() async {
        expectOfferFirst(tester);
        await tester.tapId('home-reminder-later');
        await letJournalAnswer(tester);
        // The tap scrolls the list to show the icon whole (once Home is
        // long enough to scroll): back to the top to see what's first.
        final list = tester.state<ScrollableState>(
          find
              .descendant(
                of: byId('home-screen'),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        list.position.jumpTo(0);
        await tester.pumpAndSettle();
        expectPigFirst(tester);
      }

      expect(
        find.byTooltip('Not today'),
        findsOneWidget,
        reason: "the close icon's label",
      );
      await notToday();
      expect(await tester.runAsync(app.journal.reminderOfferAnswered), isFalse);
      expect(await tester.runAsync(app.journal.reminderOfferLaterCount), 1);

      // Later the same day: still away.
      await reload('2026-10-02');
      expectPigFirst(tester);

      // The next day it's back; away again.
      clock.now = DateTime.utc(2026, 10, 3, 2);
      await reload('2026-10-03');
      await notToday();
      expect(await tester.runAsync(app.journal.reminderOfferAnswered), isFalse);

      // The day after, the third "Not today" answers it, as No thanks does.
      clock.now = DateTime.utc(2026, 10, 4, 2);
      await reload('2026-10-04');
      await notToday();
      expect(await tester.runAsync(app.journal.reminderOfferAnswered), isTrue);
      expect(await tester.runAsync(app.journal.reminderOfferLaterCount), 3);

      // Never back.
      clock.now = DateTime.utc(2026, 10, 5, 2);
      await reload('2026-10-05');
      expectPigFirst(tester);

      // Nothing asked or switched on along the way.
      expect(app.notifications.requests, 0);
      expect(app.session.accountState?.reminderOn, isNot(true));
    },
  );

  for (final (lang, locale, label) in [
    ('en', 'en_US', 'Not today'),
    ('de', 'de_DE', 'Heute nicht'),
    ('es', 'es_ES', 'Hoy no'),
    ('fr', 'fr_FR', "Pas aujourd'hui"),
    ('pt', 'pt_BR', 'Hoje não'),
  ]) {
    testWidgets('TalkBack reads the offer\'s close icon as "$label" ($lang)', (
      tester,
    ) async {
      tallPhone(tester);
      // A phone in this language, in a build that ships them all.
      final app = TestApp(
        shippedLocales: AppConfig.shippedLanguages,
        deviceLanguage: lang,
        deviceLocaleName: locale,
      );
      await tester.runAsync(app.openJournal);
      await tester.runAsync(() => spend(app, 5000, '2026-10-02'));
      await app.pump(tester);
      await settle(tester, byId('home-reminder-later'));
      expect(
        tester.getSemantics(byId('home-reminder-later')),
        isSemantics(tooltip: label, isButton: true),
      );
    });
  }

  testWidgets('Yes: the reminder on at 20:00, and the permission asked', (
    tester,
  ) async {
    final app = await openHome(
      tester,
      seed: (app) => spend(app, 5000, '2026-10-02'),
    );
    expectOfferFirst(tester);
    await tester.tapId('home-reminder-yes');
    await letJournalAnswer(tester);
    final account = app.session.accountState!;
    expect(account.reminderOn, isTrue);
    expect((account.reminderTime.hour, account.reminderTime.minute), (20, 0));
    expect(app.notifications.requests, 1);
    tester.expectScreen('home-screen');
    expect(byId('home-reminder-yes'), findsNothing);
    expectPigFirst(tester);
  });

  testWidgets('the goal card: the active goal with its numbers', (
    tester,
  ) async {
    await openHome(
      tester,
      seed: (app) async {
        await app.journal.putGoal(bike());
        await save(app, 32000, '2026-10-01');
      },
    );
    expect(byId('goal-card'), findsOneWidget);
    expect(find.text('${money(32000)} of ${money(100000)}'), findsOneWidget);
    expect(find.text('32%'), findsOneWidget);
  });

  testWidgets('this week: spent, saved and the worth count; no plan, no bar', (
    tester,
  ) async {
    await openHome(tester, seed: thisWeek);
    expect(find.text('Spent ${money(1500)}'), findsOneWidget);
    expect(find.text('Saved ${money(300)}'), findsOneWidget);
    expect(find.text('1 spend felt worth it'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('this week with a plan: the plan and its bar, spent ÷ plan', (
    tester,
  ) async {
    await openHome(
      tester,
      seed: (app) async {
        await thisWeek(app);
        await app.journal.setPlanMinor(2000);
      },
    );
    expect(find.text('Weekly plan ${money(2000)}'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      0.75,
    );
  });

  testWidgets("today's idea follows the day, and Another idea steps on", (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    await openHome(tester);
    final tip = tipForDay(DateTime(2026, 10, 2));
    expect(find.text(tipText(l10n, tip)), findsOneWidget);
    await tester.tapId('home-idea-another');
    expect(find.text(tipText(l10n, nextTip(tip))), findsOneWidget);
  });

  for (final appearance in ['light', 'dark']) {
    testWidgets(
      "today's idea in the cards' body style, 4.5:1 on its card ($appearance)",
      (tester) async {
        final l10n = await AppLocalizations.delegate.load(const Locale('en'));
        tallPhone(tester);
        final app = TestApp()..prefs.appearance = appearance;
        await tester.runAsync(app.openJournal);
        await app.pump(tester);
        await settle(tester, byId('home-idea'));
        final tip = find.text(tipText(l10n, tipForDay(DateTime(2026, 10, 2))));
        final style = tester.widget<Text>(tip).style;
        // The same as the goal card's body (decision 57).
        expect(
          style,
          tester.widget<Text>(find.text(l10n.goalCardEmptyBody)).style,
        );
        final theme = Theme.of(tester.element(tip));
        expect(style!.fontSize, theme.textTheme.bodyMedium!.fontSize);
        expect(style.color, theme.colorScheme.onSurfaceVariant);
        final card = tester.widget<Material>(
          find
              .descendant(
                of: find.ancestor(of: tip, matching: find.byType(Card)),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(contrast(style.color!, card.color!), greaterThanOrEqualTo(4.5));
      },
    );
  }

  testWidgets('a goal reached is celebrated once', (tester) async {
    tallPhone(tester);
    final app = TestApp();
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() async {
      await app.journal.putGoal(bike(target: 1000));
      await save(app, 1000, '2026-10-01');
    });
    await app.pump(tester);
    await settle(tester, find.text('You did it!'));
    expect(find.text('You did it!'), findsOneWidget);
    await tester.tapId('goal-done-close');
    await settle(tester, find.text('Reached: Bike'));
    expect(
      find.text('Reached: Bike'),
      findsOneWidget,
      reason: 'under the empty goal card',
    );
    expect(await tester.runAsync(() => app.journal.celebrated('g1')), isTrue);
    expect(byId('goal-done-screen'), findsNothing);
  });

  testWidgets(
    "a save that completes a band: the band's line, not the save reaction",
    (tester) async {
      await openHome(
        tester,
        seed: (app) async {
          await app.journal.putGoal(bike(target: 1000));
          await save(app, 150, '2026-10-01'); // 15 %: no band yet
        },
      );
      await tester.tapId('home-add');
      await tester.tapId('add-seg-saved');
      await tester.enterId('add-amount', '1'); // 100 more: 25 %, band 1
      await tester.tapId('add-submit');
      await settle(tester, find.text('Band 1 of 5 colored in!'));
      expect(find.text('Band 1 of 5 colored in!'), findsOneWidget);
      expect(find.text('Into the rainbow it goes!'), findsNothing);
    },
  );

  testWidgets("Reached: Bike opens the reached goal's read-only detail", (
    tester,
  ) async {
    await openHome(
      tester,
      seed: (app) async {
        await app.journal.putGoal(bike(target: 1000));
        await app.journal.markCelebrated('g1');
        await save(app, 1000, '2026-10-01');
      },
    );
    expect(find.text('Reached: Bike'), findsOneWidget);
    await tester.tapId('goal-card-reached');
    await settle(tester, byId('goal-screen'));
    expect(byId('goal-screen'), findsOneWidget);
    expect(byId('goal-menu'), findsNothing, reason: 'no Edit or End');
    expect(byId('goal-add-savings'), findsNothing);
  });

  testWidgets(
    'an ended goal stamped reached: no celebration, no Reached row; the line stays',
    (tester) async {
      await openHome(
        tester,
        seed: (app) async {
          // As a journal could hold it from before the store checked the
          // status: ended, yet stamped reached a moment ago. It ended, so no
          // celebration and no "Reached:" row; the pig keeps the goal line
          // for 24 h, as for any goal (the contract's C31, decision 53).
          final at = DateTime.utc(2026, 10, 2);
          await app.journal.putGoal(
            bike(target: 1000).copyWith(
              status: GoalStatus.ended,
              reachedAt: at,
              bandReachedAt: List<DateTime?>.filled(5, at),
            ),
          );
        },
      );
      tester.expectScreen('home-screen');
      expect(byId('goal-done-screen'), findsNothing);
      expect(find.text('You reached Bike!'), findsOneWidget);
      expect(find.textContaining('colored in'), findsNothing);
      expect(byId('goal-card-reached'), findsNothing);
      expect(find.text('Start a savings goal'), findsOneWidget);
    },
  );

  testWidgets(
    'a goal ended right after a band: the band line stays; an edit after End stamps nothing',
    (tester) async {
      final app = await openHome(
        tester,
        seed: (app) async {
          await app.journal.putGoal(bike(target: 1000));
          final s = await app.journal.addEntry(
            type: EntryType.saved,
            amountMinor: 300, // 30 %: band 1, stamped now
            currency: 'THB',
            localDate: '2026-10-02',
          );
          await app.journal.putGoal(
            (await app.journal.goal('g1'))!.copyWith(status: GoalStatus.ended),
          );
          // Past the target after End: nothing new is stamped.
          await app.journal.updateEntry(s.copyWith(amountMinor: 1500));
        },
      );
      expect(find.text('Band 1 of 5 colored in!'), findsOneWidget);
      expect(find.text('You reached Bike!'), findsNothing);
      expect(byId('goal-done-screen'), findsNothing);
      expect(
        tester.getSemantics(byId('home-pig')),
        isSemantics(label: 'Your pig looks delighted.'),
      );
      final g = (await tester.runAsync(() => app.journal.goal('g1')))!;
      expect(g.reachedAt, isNull);
      expect(
        [
          for (final (i, t) in g.bandReachedAt.indexed)
            if (t != null) i + 1,
        ],
        [1],
      );
    },
  );
}

/// The reminder offer's card, found by its yes button.
Finder _offerCard() => find
    .ancestor(of: byId('home-reminder-yes'), matching: find.byType(Card))
    .first;

/// Home's list, at rest: its own top, under the 8 dp of padding.
double _listTop(WidgetTester tester) => tester
    .getRect(
      find.descendant(of: byId('home-screen'), matching: find.byType(ListView)),
    )
    .top;

/// While it's unanswered, the offer is Home's first card, above the pig,
/// with 16 dp under it.
void expectOfferFirst(WidgetTester tester) {
  final card = tester.getRect(_offerCard());
  expect(card.top, moreOrLessEquals(_listTop(tester) + 8), reason: 'first');
  expect(
    tester.getRect(byId('home-pig')).top,
    moreOrLessEquals(card.bottom + 16),
    reason: 'the pig 16 dp under the offer',
  );
}

/// Answered, the offer is gone and the pig is first again.
void expectPigFirst(WidgetTester tester) {
  expect(find.text('A gentle nudge?'), findsNothing);
  expect(
    tester.getRect(byId('home-pig')).top,
    moreOrLessEquals(_listTop(tester) + 8),
    reason: 'the pig first again',
  );
}
