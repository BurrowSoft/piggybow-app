// Goldens: the year in review (feature 45) at 320 dp ×2: each of its cards,
// light; its share card, light and dark with the amounts hidden, and light
// with them shown; Home's card and the row in Me, light. And their layout in
// every case of the matrix.
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/features/review/year_share.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/router.dart';
import 'package:piggybow/summary/year_review.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import '../helpers/goldens.dart';
import 'layout_matrix.dart';
import 'stress.dart';

/// YR1–YR12: 2 December 2026 (08:30 in Bangkok), and a year in US dollars
/// with every card's facts; the pig has no name, so the titles say "your
/// pig".
void main() {
  setUpAll(loadAppFonts);

  final december = DateTime.utc(2026, 12, 2, 1, 30);
  final made = DateTime.utc(2026, 1, 5);

  const stateIds = {
    ReviewCard.intro: 'YR1',
    ReviewCard.noted: 'YR2',
    ReviewCard.saved: 'YR3',
    ReviewCard.worth: 'YR4',
    ReviewCard.goalsReached: 'YR5',
    ReviewCard.goalProgress: 'YR6',
    ReviewCard.calm: 'YR7',
    ReviewCard.thanks: 'YR8',
  };

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Finder listIn(String id) =>
      find.descendant(of: byId(id), matching: find.byType(Scrollable)).first;

  /// 14 entries: Fun has four "worth it", March is the calmest month, $650.00
  /// put aside (two saves, a take-out from the trip). With [reached], two
  /// goals reached, the 40-character name first; without, none, and the
  /// trip on its way at 15%.
  Future<void> seedYear(TestApp app, {required bool reached}) async {
    final store = app.journal;
    await store.putGoal(
      Goal(
        id: 'trip',
        name: 'Trip',
        targetMinor: 100000,
        createdAt: made,
        updatedAt: made,
      ),
    );
    if (reached) {
      for (final (id, name, at) in [
        ('g-bike', goal40, DateTime.utc(2026, 7, 20, 5)),
        ('g-tent', 'Camping tent', DateTime.utc(2026, 10, 3, 5)),
      ]) {
        await store.putGoal(
          Goal(
            id: id,
            name: name,
            targetMinor: 120000,
            status: GoalStatus.reached,
            reachedAt: at,
            createdAt: made,
            updatedAt: at,
          ),
        );
        await store.markCelebrated(id);
      }
    }
    Future<void> spend(String date, SpendCategory category, [Feeling? feeling]) =>
        store.addEntry(
          type: EntryType.spent,
          amountMinor: 4550,
          currency: 'USD',
          localDate: date,
          category: category,
          feeling: feeling,
        );
    await spend('2026-01-10', SpendCategory.groceries);
    await store.addEntry(
      type: EntryType.saved,
      amountMinor: 50000,
      currency: 'USD',
      localDate: '2026-02-01',
      noGoal: true,
    );
    for (final (date, category, feeling) in [
      ('2026-03-05', SpendCategory.fun, Feeling.worthIt),
      ('2026-03-12', SpendCategory.fun, Feeling.worthIt),
      ('2026-03-19', SpendCategory.fun, Feeling.worthIt),
      ('2026-03-26', SpendCategory.food, Feeling.worthIt),
      ('2026-03-28', SpendCategory.food, Feeling.notSure),
      ('2026-06-02', SpendCategory.fun, Feeling.worthIt),
      ('2026-06-09', SpendCategory.food, Feeling.worthIt),
      ('2026-06-16', SpendCategory.transport, Feeling.notReally),
      ('2026-06-23', SpendCategory.shopping, Feeling.notReally),
      ('2026-06-30', SpendCategory.groceries, Feeling.notSure),
    ]) {
      await spend(date, category, feeling);
    }
    await store.addEntry(
      type: EntryType.saved,
      amountMinor: 25000,
      currency: 'USD',
      localDate: '2026-08-01',
      goalId: 'trip',
    );
    await store.takeOut(
      goalId: 'trip',
      amountMinor: 10000,
      currency: 'USD',
      localDate: '2026-10-01',
    );
  }

  /// The app at [location] (the review, unless said), in [c], once [ready]
  /// is on screen.
  Future<TestApp> open(
    WidgetTester tester,
    LayoutCase c, {
    required bool reached,
    String location = ReviewRoutes.review,
    String ready = 'yir-card-intro',
    (String, String, String)? language,
  }) async {
    setLayout(tester, c);
    // Another language: a phone set to it (language, country, locale).
    final app =
        (language == null
              ? TestApp(currency: 'USD', clock: MovableClock(december))
              : TestApp(
                  currency: 'USD',
                  clock: MovableClock(december),
                  shippedLocales: AppConfig.shippedLanguages,
                  deviceLanguage: language.$1,
                  deviceCountry: language.$2,
                  deviceLocaleName: language.$3,
                ))
          ..prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() => seedYear(app, reached: reached));
    await app.pump(tester, location: location);
    await settle(tester, byId(ready));
    return app;
  }

  /// The layout checks over the whole of [list], scrolled top to bottom,
  /// then back to its top.
  Future<void> checkScrolled(
    WidgetTester tester,
    Finder list,
    String reason,
  ) async {
    final position = tester.state<ScrollableState>(list).position;
    position.jumpTo(0);
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await expectSoundLayout(
        tester,
        reason: '$reason at ${position.pixels.round()}',
      );
      if (position.pixels >= position.maxScrollExtent) break;
      position.jumpTo(
        (position.pixels + position.viewportDimension * 0.7).clamp(
          0.0,
          position.maxScrollExtent,
        ),
      );
      await tester.pump();
    }
    position.jumpTo(0);
    await tester.pumpAndSettle();
  }

  bool lightGolden(LayoutCase c) =>
      c.takesGolden && c.brightness == Brightness.light;

  for (final c in layoutCases) {
    testWidgets('YR1–YR8 the year in review, card by card ($c)', (
      tester,
    ) async {
      await open(tester, c, reached: true);
      const cards = [
        ReviewCard.intro,
        ReviewCard.noted,
        ReviewCard.saved,
        ReviewCard.worth,
        ReviewCard.goalsReached,
        ReviewCard.calm,
        ReviewCard.thanks,
      ];
      for (final (i, card) in cards.indexed) {
        if (i > 0) await tester.tapId('yir-next');
        final id = 'yir-card-${card.id}';
        expect(byId(id), findsOneWidget, reason: id);
        await checkScrolled(tester, listIn(id), '${stateIds[card]} $c');
        if (lightGolden(c)) {
          await expectLayoutGoldens(
            tester,
            c,
            listIn(id),
            screen: 'year-review',
            state: card.id,
            stateId: stateIds[card]!,
          );
        }
      }
    });

    // Card 6 in each other language: its line is the one that says what
    // the calmest month means.
    if (lightGolden(c)) {
      for (final language in const [
        ('de', 'DE', 'de_DE'),
        ('pt', 'BR', 'pt_BR'),
        ('es', 'ES', 'es_ES'),
        ('fr', 'FR', 'fr_FR'),
      ]) {
        testWidgets('YR7 the calmest month in ${language.$1} ($c)', (
          tester,
        ) async {
          await open(tester, c, reached: true, language: language);
          // Intro, noted, saved, worth, goals reached, then the calm card.
          for (var i = 0; i < 5; i++) {
            await tester.tapId('yir-next');
          }
          final id = 'yir-card-${ReviewCard.calm.id}';
          expect(byId(id), findsOneWidget, reason: id);
          await checkScrolled(tester, listIn(id), 'YR7 ${language.$1} $c');
          await expectLayoutGoldens(
            tester,
            c,
            listIn(id),
            screen: 'year-review',
            state: '${ReviewCard.calm.id}-${language.$1}',
            stateId: 'YR7',
          );
        });
      }
    }

    testWidgets('YR6 a goal on its way, with none reached ($c)', (
      tester,
    ) async {
      await open(tester, c, reached: false);
      for (var i = 0; i < 4; i++) {
        await tester.tapId('yir-next');
      }
      const id = 'yir-card-goal-progress';
      expect(byId(id), findsOneWidget);
      expect(find.text('Trip is 15% of the way.'), findsOneWidget);
      await checkScrolled(tester, listIn(id), 'YR6 $c');
      if (lightGolden(c)) {
        await expectLayoutGoldens(
          tester,
          c,
          listIn(id),
          screen: 'year-review',
          state: ReviewCard.goalProgress.id,
          stateId: 'YR6',
        );
      }
    });

    testWidgets('YR9–YR10 the share card, amounts hidden then shown ($c)', (
      tester,
    ) async {
      await open(tester, c, reached: true);
      for (var i = 0; i < 6; i++) {
        await tester.tapId('yir-next');
      }
      await tester.tapId('yir-share');
      await settle(tester, byId('yir-share-screen'));
      await checkScrolled(tester, listIn('yir-share-screen'), 'YR9 $c');
      // The card alone, whole: it's the picture shared.
      if (c.takesGolden) {
        await expectGolden(
          tester,
          find.byType(YearShareCard),
          screen: 'year-share',
          state: 'hidden',
          stateId: 'YR9',
          brightness: c.brightness,
          width: c.width.toInt(),
          textScale: c.textScale.toInt(),
        );
      }
      await tester.tapId('yir-share-amounts');
      await checkScrolled(tester, listIn('yir-share-screen'), 'YR10 $c');
      if (lightGolden(c)) {
        await expectGolden(
          tester,
          find.byType(YearShareCard),
          screen: 'year-share',
          state: 'shown',
          stateId: 'YR10',
          brightness: c.brightness,
          width: c.width.toInt(),
          textScale: c.textScale.toInt(),
        );
      }
    });

    testWidgets("YR11 Home's year in review card ($c)", (tester) async {
      await open(
        tester,
        c,
        reached: true,
        location: AppTab.home.path,
        ready: 'home-idea',
      );
      await tester.revealId('home-year-review');
      await tester.pumpAndSettle();
      await expectSoundLayout(tester, reason: 'YR11 $c');
      if (lightGolden(c)) {
        await expectGolden(
          tester,
          byId('home-year-review'),
          screen: 'home',
          state: 'year-review-card',
          stateId: 'YR11',
          brightness: c.brightness,
          width: c.width.toInt(),
          textScale: c.textScale.toInt(),
        );
      }
    });

    testWidgets('YR12 the row in Me → Your pig ($c)', (tester) async {
      await open(
        tester,
        c,
        reached: true,
        location: AppTab.me.path,
        ready: 'me-year-review',
      );
      await tester.revealId('me-year-review');
      await tester.pumpAndSettle();
      await expectSoundLayout(tester, reason: 'YR12 $c');
      if (lightGolden(c)) {
        await expectLayoutGolden(
          tester,
          c,
          screen: 'me',
          state: 'year-review-row',
          stateId: 'YR12',
        );
      }
    });
  }
}
