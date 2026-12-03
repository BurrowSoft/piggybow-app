import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/challenges/challenges.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';

import 'helpers.dart';

/// Gentle challenges' screens (feature 41): Me → Your pig's row and the
/// page (the four, what counts, one at a time, its progress in words, a
/// silent stop, the ones done with their month); Home's quiet line while
/// one is on; the pig's moment when one is done, once; and the wait list's
/// line while waiting counts. (Tests run on Friday 2 October 2026.)
void main() {
  final en = lookupAppLocalizations(const Locale('en'));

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
    final app = TestApp();
    await tester.runAsync(app.openJournal);
    if (seed != null) await tester.runAsync(() => seed(app));
    await app.pump(tester, location: location);
    await tester.pumpAndSettle();
    return app;
  }

  Finder textIn(String id, String text) =>
      find.descendant(of: byId(id), matching: find.text(text));

  Future<void> openPage(WidgetTester tester) async {
    await settle(tester, byId('me-happy'));
    await tester.tapId('me-challenges');
    await settle(tester, byId('challenges-screen'));
  }

  testWidgets('Me → Gentle challenges: the four with what counts; one on, '
      'its progress in words; the others wait; a silent stop', (tester) async {
    final app = await open(tester, location: '/me');
    await tester.revealId('me-challenges');
    expect(textIn('me-challenges', en.chMeRow), findsOneWidget);
    expect(textIn('me-challenges', en.chMeRowSub), findsOneWidget);
    await openPage(tester);
    for (final (kind, name, how) in [
      (ChallengeKind.noSpendWeekend, en.chNoSpendWeekend, en.chNoSpendWeekendHow),
      (ChallengeKind.saveWeekly, en.chSaveWeekly, en.chSaveWeeklyHow),
      (ChallengeKind.noteSevenDays, en.chNoteWeek, en.chNoteWeekHow),
      (ChallengeKind.waitWants, en.chWaitWants, en.chWaitWantsHow),
    ]) {
      await tester.revealId('challenge-${kind.id}');
      expect(textIn('challenge-${kind.id}', name), findsOneWidget);
      expect(textIn('challenge-${kind.id}', how), findsOneWidget);
      expect(byId('challenge-start-${kind.id}'), findsOneWidget);
    }
    expect(en.chNoteWeek, 'Note 7 days');
    expect(en.chNoSpendWeekendHow, 'Mark a Saturday and Sunday "Nothing today".');

    await tester.tapId('challenge-start-note_seven_days');
    await tester.pumpAndSettle();
    expect(
      (await tester.runAsync(app.journal.activeChallenge))!.kind,
      ChallengeKind.noteSevenDays,
    );
    expect(
      textIn('challenge-progress', en.chProgressDays(0, 7)),
      findsOneWidget,
    );
    expect(en.chProgressDays(0, 7), '0 of 7 days');
    for (final other in ['no_spend_weekend', 'save_weekly', 'wait_wants']) {
      await tester.revealId('challenge-$other');
      expect(byId('challenge-start-$other'), findsNothing, reason: other);
      expect(textIn('challenge-busy-$other', en.chOneAtATime), findsOneWidget);
    }

    await tester.revealId('challenge-stop');
    await tester.tapId('challenge-stop');
    await tester.pumpAndSettle();
    expect(await tester.runAsync(app.journal.activeChallenge), isNull);
    expect(await tester.runAsync(app.journal.challengesDone), isEmpty,
        reason: 'nothing recorded');
    expect(find.byType(SnackBar), findsNothing, reason: 'silent');
    expect(find.byType(AlertDialog), findsNothing);
    await tester.revealId('challenge-start-no_spend_weekend');
    expect(byId('challenge-start-no_spend_weekend'), findsOneWidget);
  });

  testWidgets("Home's quiet line while one is on, opening the page; none "
      'without one', (tester) async {
    await open(
      tester,
      seed: (app) => app.journal.startChallenge(
        ChallengeKind.waitWants,
        today: '2026-10-02',
      ),
    );
    await settle(tester, byId('home-week'));
    await tester.revealId('home-challenge');
    final line = en.chHomeLine(en.chProgressWants(0));
    expect(line, 'Your challenge: 0 of 3 wants waited for');
    expect(textIn('home-challenge', line), findsOneWidget);
    expect(byId('home-want'), findsNothing, reason: 'no card, no nudge');
    await tester.tapId('home-challenge');
    await settle(tester, byId('challenges-screen'));
    tester.expectScreen('challenges-screen');
  });

  testWidgets("Home's line: its text at the cards' text start, a chevron "
      'at its end, a 48 dp row, and it says it opens the challenge', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(
      tester,
      seed: (app) => app.journal.startChallenge(
        ChallengeKind.noteSevenDays,
        today: '2026-10-02',
      ),
    );
    await settle(tester, byId('home-week'));
    await tester.revealId('home-challenge');
    final line = en.chHomeLine(en.chProgressDays(0, 7));
    // The cards sit 20 dp in (the list's 16 and a card's 4), and their text
    // 16 dp further: 36 dp on a 360 dp screen.
    expect(
      tester.getTopLeft(textIn('home-challenge', line)).dx,
      36,
      reason: "the cards' inner text start",
    );
    final chevron = find.descendant(
      of: byId('home-challenge'),
      matching: find.byIcon(Icons.chevron_right),
    );
    expect(chevron, findsOneWidget);
    expect(
      tester.getTopRight(chevron).dx,
      360 - 36,
      reason: "the chevron ends where the cards' text does",
    );
    expect(
      tester.getSize(byId('home-challenge')).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester.getSemantics(byId('home-challenge')),
      isSemantics(
        label: line,
        hint: en.chHomeLineHint,
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(en.chHomeLineHint, 'Opens the challenge');
    semantics.dispose();
  });

  testWidgets('no challenge on: no line on Home', (tester) async {
    await open(tester);
    await settle(tester, byId('home-week'));
    tester.expectScreen('home-screen');
    expect(byId('home-challenge'), findsNothing);
  });

  testWidgets("done: the pig's moment once, then it's listed with its "
      'month, and no longer on', (tester) async {
    final app = await open(
      tester,
      seed: (app) async {
        await app.journal.startChallenge(
          ChallengeKind.noSpendWeekend,
          today: '2026-10-02',
        );
        await app.journal.markNothingDay('2026-10-03');
        await app.journal.markNothingDay('2026-10-04');
      },
    );
    await settle(tester, find.text(en.chDone(en.chNoSpendWeekend)));
    expect(
      find.text(en.chDone(en.chNoSpendWeekend)),
      findsOneWidget,
      reason: "the pig's line",
    );
    expect(en.chDone(en.chNoSpendWeekend), 'You did it: No-spend weekend.');
    expect(await tester.runAsync(app.journal.activeChallenge), isNull);
    expect(await tester.runAsync(app.journal.challengesDone), [
      const DoneChallenge(ChallengeKind.noSpendWeekend, '2026-10-02'),
    ]);
    expect(byId('home-challenge'), findsNothing);

    await tester.tapId('tab-me');
    await openPage(tester);
    await tester.revealId('challenge-done-0');
    expect(textIn('challenge-done-0', en.chNoSpendWeekend), findsOneWidget);
    expect(textIn('challenge-done-0', 'October 2026'), findsOneWidget);
  });

  testWidgets("the wait list says waiting counts, only while it's on", (
    tester,
  ) async {
    final app = await open(tester, location: '/me/wants');
    await settle(tester, byId('wants-intro'));
    tester.expectScreen('wants-screen');
    expect(byId('wants-challenge'), findsNothing);
    await tester.runAsync(
      () => app.journal.startChallenge(
        ChallengeKind.waitWants,
        today: '2026-10-02',
      ),
    );
    await tester.pumpAndSettle();
    expect(textIn('wants-challenge', en.chWaitListLine), findsOneWidget);
  });
}
