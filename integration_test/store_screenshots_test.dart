// The App Store's iPhone screenshots (6.9", 1320 x 2868), on a simulator
// (.github/workflows/ios-screenshots.yaml). Never part of CI's tests: run
// only by `flutter drive`, staging flavor, which alone compiles the launch
// fixtures (kLaunchFixtures). The journal is the store fixtures' test data,
// never anyone's own. One fixture per run, because a fixture is written only
// into a blank journal: SHOT_SET=STORE1 makes shots 1, 3, 4, 5 and 6, and
// SHOT_SET=STORE2 makes shot 2.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:piggybow/features/add/entry_sheet.dart' show EntrySheet;
import 'package:piggybow/features/goal/goal_screens.dart' show GoalDetailScreen;
import 'package:piggybow/features/me/me_screen.dart' show MeScreen;
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/main.dart' as app;
import 'package:piggybow/tips/tips.dart' show tipForDay, tipText;

const _set = String.fromEnvironment('SHOT_SET');

Finder _id(String id) => find.bySemanticsIdentifier(id);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> start(WidgetTester tester) async {
    // The route a launch with the fixture asks for: main() reads it.
    binding.platformDispatcher.defaultRouteNameTestValue = '/fixture/$_set';
    app.main();
    for (var i = 0; i < 100 && _id('home-screen').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(_id('fixture-error'), findsNothing, reason: 'the fixture wrote');
    expect(_id('home-screen'), findsOneWidget);
    await tester.pumpAndSettle();
  }

  // A list builds only the rows near the screen, so a row further down
  // doesn't exist until its list is scrolled: [within] is the screen or
  // sheet whose list holds the row (the list is its first Scrollable).
  Finder listIn(Finder within) =>
      find.descendant(of: within, matching: find.byType(Scrollable)).first;

  Future<void> reach(WidgetTester tester, String id, Finder within) async {
    await tester.scrollUntilVisible(_id(id).first, 200, scrollable: listIn(within));
  }

  Future<void> tap(WidgetTester tester, String id, {Finder? within}) async {
    if (within != null) await reach(tester, id, within);
    await tester.ensureVisible(_id(id).first);
    await tester.pumpAndSettle();
    await tester.tap(_id(id).first);
    await tester.pumpAndSettle();
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await tester.pumpAndSettle();
    // The store build has none of these: no AI tip, no Plus, prod's languages
    // only (the run passes prod's defines for them).
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold).first));
    expect(find.text(l10n.ideaWrittenByAi), findsNothing, reason: name);
    expect(_id('home-idea-ai'), findsNothing, reason: name);
    expect(_id('me-plus'), findsNothing, reason: name);
    expect(_id('sum-patterns-see-plus'), findsNothing, reason: name);
    expect(l10n.localeName, 'en', reason: name);
    await binding.takeScreenshot(name);
  }

  testWidgets('the store shots, set $_set', (tester) async {
    expect(_set, anyOf('STORE1', 'STORE2'), reason: 'SHOT_SET');
    await start(tester);

    if (_set == 'STORE2') {
      // 2. Goal reached: the last $50.00 of "Trip to Japan".
      await tap(tester, 'goal-card');
      await tap(tester, 'goal-add-savings', within: find.byType(GoalDetailScreen));
      await tester.enterText(_id('add-amount'), '50');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tap(tester, 'add-submit', within: find.byType(EntrySheet));
      expect(_id('goal-done-screen'), findsOneWidget);
      await shot(tester, '02-goal-reached');
      return;
    }

    // 1. Home: the built-in idea of the fixture's day, never an AI one.
    final homeL10n = AppLocalizations.of(tester.element(_id('home-screen')));
    final tip = tipText(homeL10n, tipForDay(DateTime.utc(2026, 11, 18)));
    expect(find.textContaining(tip), findsOneWidget, reason: 'the static tip');
    await shot(tester, '01-home');

    // 4. Summary, the week.
    await tap(tester, 'tab-summary');
    await tap(tester, 'sum-week');
    await shot(tester, '04-summary-week');

    // 5. Timeline, All.
    await tap(tester, 'tab-timeline');
    await tap(tester, 'tl-filter-all');
    await shot(tester, '05-timeline');

    // 6. Me -> Your privacy: the iPhone's own line (2.3.10).
    await tap(tester, 'tab-me');
    await tap(tester, 'me-privacy', within: find.byType(MeScreen));
    final l10n = AppLocalizations.of(tester.element(_id('me-privacy-screen')));
    expect(find.textContaining(l10n.privacy1Ios), findsOneWidget);
    // Every text on screen is built, so this covers all the shot shows;
    // findRichText also reads a bare RichText, not only Text widgets.
    for (final word in ['Android', 'Google', 'Play']) {
      expect(find.textContaining(word, findRichText: true), findsNothing, reason: word);
    }
    await shot(tester, '06-privacy');

    // 3. The Add sheet, filled, never added (last: nothing is saved).
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, 'tab-home');
    await tap(tester, 'home-add');
    await tester.enterText(_id('add-amount'), '18.50');
    final sheet = find.byType(EntrySheet);
    await tap(tester, 'add-cat-food', within: sheet);
    await tap(tester, 'add-feel-worth', within: sheet);
    await reach(tester, 'add-note', sheet);
    await tester.enterText(_id('add-note'), 'Dinner with friends');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    // Back to the sheet's top, so the amount is in the shot.
    tester.state<ScrollableState>(listIn(sheet)).position.jumpTo(0);
    await tester.pumpAndSettle();
    await shot(tester, '03-add-sheet');
  });
}
