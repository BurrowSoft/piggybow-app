import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/share_card.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/money/money.dart';
import 'package:share_plus/share_plus.dart';

import 'helpers.dart';

/// Sharing a reached goal (feature 38): only a reached goal has "Share this
/// goal", on its page and at the moment it's reached; the preview's card
/// holds the goal's name and the month it was reached with the pig, and
/// what's saved only with "Show amounts"; nothing else is on it; "Share"
/// hands the PNG alone to the share sheet, and it's deleted after.
void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  String thb(int minor) => formatMoney(minor, 'THB', 'en_US');

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// "Bike" reached today (tests run on Friday 2 October 2026 in Bangkok)
  /// by two saves going past its ฿1,000 target: ฿1,100 saved. And an active
  /// goal, "Trip", and an ended one, "Car". Unless [celebrated], a page in
  /// the Home tab has Bike's celebration pushed over it, once (plan §3.4).
  Future<TestApp> open(
    WidgetTester tester, {
    required String location,
    TestApp? app,
    String? pigName,
    bool celebrated = false,
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final a = app ?? TestApp();
    await tester.runAsync(a.openJournal);
    await tester.runAsync(() async {
      if (pigName != null) await a.prefs.setPigName(pigName);
      final t = DateTime.utc(2026, 9, 1);
      Goal goal(String id, String name, {GoalStatus? status}) => Goal(
        id: id,
        name: name,
        targetMinor: 100000,
        createdAt: t,
        updatedAt: t,
        status: status ?? GoalStatus.active,
      );
      await a.journal.putGoal(goal('g1', 'Bike'));
      for (final (day, minor) in [('2026-10-01', 60000), ('2026-10-02', 50000)]) {
        await a.journal.addEntry(
          type: EntryType.saved,
          amountMinor: minor,
          currency: 'THB',
          localDate: day,
          goalId: 'g1',
        );
      }
      await a.journal.putGoal(goal('g2', 'Trip'));
      await a.journal.putGoal(goal('g3', 'Car', status: GoalStatus.ended));
      if (celebrated) await a.journal.markCelebrated('g1');
    });
    await a.pump(tester, location: location);
    await tester.pumpAndSettle();
    return a;
  }

  /// Every text the share card holds, in order.
  List<String> cardTexts(WidgetTester tester) => [
    for (final t in tester.widgetList<Text>(
      find.descendant(of: byId('goal-share-card'), matching: find.byType(Text)),
    ))
      t.data ?? t.textSpan!.toPlainText(),
  ];

  Future<void> openPreview(WidgetTester tester) async {
    await settle(tester, byId('goal-share'));
    await tester.tapId('goal-share');
    await settle(tester, byId('goal-share-card'));
  }

  testWidgets("a reached goal's page: \"Share this goal\" opens the preview", (
    tester,
  ) async {
    final app = await open(tester, location: '/me/reached/g1');
    expect((await tester.runAsync(() => app.journal.goal('g1')))!.status,
        GoalStatus.reached);
    await settle(tester, byId('goal-share'));
    expect(
      find.descendant(of: byId('goal-share'), matching: find.text(en.goalShare)),
      findsOneWidget,
    );
    await tester.tapId('goal-share');
    await settle(tester, byId('goal-share-screen'));
    tester.expectScreen('goal-share-screen');
    // × goes back to the goal.
    await tester.tapId('goal-share-close');
    await tester.pumpAndSettle();
    expect(byId('goal-share-screen'), findsNothing);
    expect(byId('goal-share'), findsOneWidget);
  });

  for (final (id, why) in const [('g2', 'active'), ('g3', 'ended')]) {
    testWidgets('an $why goal has no "Share this goal"', (tester) async {
      // Bike already celebrated: nothing is pushed over this goal's page.
      await open(tester, location: '/home/goal/$id', celebrated: true);
      await settle(tester, byId('goal-screen'));
      tester.expectScreen('goal-screen');
      expect(byId('goal-share'), findsNothing);
    });
  }

  testWidgets('the goal reached: "Share this goal" between "Start a new '
      'goal" and "Done", outlined', (tester) async {
    // Bike already celebrated: the screen tested is this route's own, not
    // the one Home would push over it.
    await open(tester, location: '/home/goal/g1/done', celebrated: true);
    await settle(tester, byId('goal-done-share'));
    final ids = ['goal-done-new', 'goal-done-share', 'goal-done-close'];
    final tops = [for (final id in ids) tester.getTopLeft(byId(id)).dy];
    expect(tops, [...tops]..sort(), reason: 'in this order');
    for (final (id, type) in const [
      ('goal-done-new', FilledButton),
      ('goal-done-share', OutlinedButton),
      ('goal-done-close', TextButton),
    ]) {
      expect(
        find.descendant(of: byId(id), matching: find.byType(type)),
        findsOneWidget,
        reason: id,
      );
    }
    await tester.tapId('goal-done-share');
    await settle(tester, byId('goal-share-card'));
    tester.expectScreen('goal-share-screen');
  });

  testWidgets('the card: its name, the month with the pig, nothing else; '
      'what is saved only with "Show amounts"', (tester) async {
    await open(tester, location: '/me/reached/g1', pigName: 'Mochi');
    await openPreview(tester);
    final reached = en.goalShareReached('October 2026', 'Mochi');
    expect(reached, 'Reached in October 2026 with Mochi');
    // Exactly these, so no day, date, category or note is on it.
    expect(cardTexts(tester), ['Bike', reached]);
    // Off at first.
    expect(
      tester.widget<SwitchListTile>(
        find.descendant(
          of: byId('goal-share-amounts'),
          matching: find.byType(SwitchListTile),
        ),
      ).value,
      isFalse,
    );

    await tester.tapId('goal-share-amounts');
    await tester.pumpAndSettle();
    // What is saved now: past the ฿1,000 target.
    expect(cardTexts(tester), ['Bike', reached, en.goalShareSaved(thb(110000))]);
  });

  testWidgets('no name for the pig: "with your pig"', (tester) async {
    await open(tester, location: '/me/reached/g1');
    await openPreview(tester);
    expect(cardTexts(tester), [
      'Bike',
      en.goalShareReached('October 2026', en.yirYourPig),
    ]);
  });

  testWidgets("the month in the app's language (a German phone)", (
    tester,
  ) async {
    final app = TestApp(
      shippedLocales: AppConfig.shippedLanguages,
      deviceLanguage: 'de',
      deviceCountry: 'DE',
      deviceLocaleName: 'de_DE',
    );
    await open(tester, location: '/me/reached/g1', app: app);
    await openPreview(tester);
    expect(
      cardTexts(tester).last,
      'Erreicht im Oktober 2026 mit deinem Schweinchen',
    );
  });

  testWidgets('"Share": the PNG alone, piggybow-goal.png, deleted after', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('pb_goal_share');
    addTearDown(() => temp.deleteSync(recursive: true));
    final shared = <XFile>[];
    String? path;
    var existed = false;
    ShareCardHooks.current = ShareCardHooks(
      render: (_) async => const [137, 80, 78, 71],
      share: (file) async {
        shared.add(file);
        path = file.path;
        existed = File(file.path).existsSync();
      },
      cache: () async => temp,
    );
    addTearDown(() => ShareCardHooks.current = const ShareCardHooks());
    await open(tester, location: '/me/reached/g1');
    await openPreview(tester);
    await tester.ensureVisible(byId('goal-share-send'));
    await tester.pumpAndSettle();
    await tester.tap(byId('goal-share-send'));
    await tester.pump();
    // The cache folder runs on real time: frames between, up to 6 s.
    for (var i = 0; i < 300; i++) {
      if (shared.isNotEmpty && path != null && !File(path!).existsSync()) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(shared, hasLength(1), reason: 'the picture alone');
    expect(shared.single.name, 'piggybow-goal.png');
    expect(shared.single.mimeType, 'image/png');
    expect(existed, isTrue);
    expect(path, contains('${Platform.pathSeparator}export'));
    expect(File(path!).existsSync(), isFalse, reason: 'deleted after');
    tester.expectScreen('goal-share-screen');
  });
}
