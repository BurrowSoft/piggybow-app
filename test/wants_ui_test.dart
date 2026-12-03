import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/money/money.dart';
import 'package:piggybow/wants/want.dart';

import 'helpers.dart';

/// The wait list's screens (feature 35): Me's row and the list, "Add
/// something", Remove with Undo, a want answered early; Home's card when one
/// is due (the name, "Still want it?", "Let it go" and "Yes, add it" at the
/// same weight, "Ask me tomorrow" under them); what each answer does; and
/// what was let go in Summary and the monthly letter, never in Spent.
void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  String thb(int minor) => formatMoney(minor, 'THB', 'en_US');

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// The app at [location] (tests run on Friday 2 October 2026, 08:30 in
  /// Bangkok), after [seed].
  Future<TestApp> open(
    WidgetTester tester, {
    String location = '/',
    Future<void> Function(TestApp app)? seed,
    TestApp? app,
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final a = app ?? TestApp();
    await tester.runAsync(a.openJournal);
    if (seed != null) await tester.runAsync(() => seed(a));
    await a.pump(tester, location: location);
    await tester.pumpAndSettle();
    return a;
  }

  Future<Want> want(
    TestApp app,
    String name, {
    int? amount,
    int wait = 1,
    String on = '2026-10-01',
  }) => app.journal.addWant(
    name: name,
    amountMinor: amount,
    currency: 'THB',
    waitDays: wait,
    today: on,
  );

  Future<List<Want>> wants(WidgetTester tester, TestApp app) async =>
      (await tester.runAsync(app.journal.wants))!;

  Finder textIn(String id, String text) =>
      find.descendant(of: byId(id), matching: find.text(text));

  group('Me → Wait list', () {
    testWidgets('the count; the list, oldest first, with when each asks; '
        '"Add something" puts one on it', (tester) async {
      final app = await open(
        tester,
        location: '/me',
        seed: (app) async {
          await want(app, 'Boots', amount: 120000, wait: 7);
          await want(app, 'New headphones', on: '2026-10-02');
        },
      );
      await settle(tester, byId('me-happy'));
      await tester.revealId('me-wants');
      expect(textIn('me-wants', en.meWaitList), findsOneWidget);
      expect(textIn('me-wants', en.meWaitListSub(2)), findsOneWidget);
      expect(en.meWaitListSub(2), '2 things waiting');

      await tester.tapId('me-wants');
      await settle(tester, byId('wants-screen'));
      tester.expectScreen('wants-screen');
      expect(find.text(en.waitIntro), findsOneWidget);
      final [boots, headphones] = await wants(tester, app);
      expect(
        textIn('want-row-${boots.id}', '${thb(120000)} · Asks on Thu, Oct 8'),
        findsOneWidget,
      );
      expect(
        textIn('want-row-${headphones.id}', en.waitAsksTomorrow),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(byId('want-row-${boots.id}')).dy,
        lessThan(tester.getTopLeft(byId('want-row-${headphones.id}')).dy),
        reason: 'oldest first',
      );

      await tester.tapId('wants-add');
      await settle(tester, byId('want-sheet'));
      // Over the tab bar (the root navigator), not under it.
      expect(
        tester.getRect(byId('want-sheet')).bottom,
        greaterThan(tester.getRect(byId('tab-me')).top),
      );
      // The example under the field, there before and after typing.
      expect(textIn('want-sheet', en.waitNameHint), findsOneWidget);
      final save = find.descendant(
        of: byId('want-save'),
        matching: find.byType(FilledButton),
      );
      expect(tester.widget<FilledButton>(save).onPressed, isNull,
          reason: 'nothing to save without a name');
      // The count shows only over the last 10 characters.
      await tester.enterId('want-name', 'x' * 29);
      expect(textIn('want-sheet', '29/40'), findsNothing);
      await tester.enterId('want-name', 'x' * 30);
      expect(textIn('want-sheet', '30/40'), findsOneWidget);
      // The amount's label always floats: no band under a wrapped one.
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: byId('want-amount'),
                matching: find.byType(TextField),
              ),
            )
            .decoration!
            .floatingLabelBehavior,
        FloatingLabelBehavior.always,
      );
      await tester.enterId('want-name', '  Desk lamp ');
      expect(textIn('want-sheet', '9/40'), findsNothing);
      expect(textIn('want-sheet', en.waitNameHint), findsOneWidget);
      await tester.enterId('want-amount', '45');
      await tester.tapId('want-wait-7');
      await tester.tapId('want-save');
      await tester.pumpAndSettle();
      expect(byId('want-sheet'), findsNothing);

      final lamp = (await wants(tester, app)).last;
      expect(lamp.name, 'Desk lamp');
      expect(lamp.amountMinor, 4500);
      expect(lamp.waitDays, 7);
      expect((lamp.addedOn, lamp.dueOn), ('2026-10-02', '2026-10-09'));
      expect(
        textIn('want-row-${lamp.id}', '${thb(4500)} · Asks on Fri, Oct 9'),
        findsOneWidget,
      );
    });

    testWidgets('an amount that isn\'t one is said, and nothing is saved', (
      tester,
    ) async {
      final app = await open(tester, location: '/me/wants');
      await settle(tester, byId('wants-empty'));
      expect(find.text(en.waitEmpty), findsOneWidget);
      await tester.tapId('wants-add');
      await settle(tester, byId('want-sheet'));
      await tester.enterId('want-name', 'Shoes');
      await tester.enterId('want-amount', '0');
      await tester.tapId('want-save');
      await tester.pumpAndSettle();
      expect(find.text(en.addAmountError), findsOneWidget);
      expect(await wants(tester, app), isEmpty);
    });

    testWidgets('Remove: off the list, and Undo puts it back', (tester) async {
      late Want boots;
      final app = await open(
        tester,
        location: '/me/wants',
        seed: (app) async => boots = await want(app, 'Boots', wait: 7),
      );
      await settle(tester, byId('want-row-${boots.id}'));
      await tester.tapId('want-row-menu-${boots.id}');
      await tester.pumpAndSettle();
      await tester.tapId('want-remove-${boots.id}');
      await tester.pumpAndSettle();
      expect(await wants(tester, app), isEmpty);
      tester.expectScreen('wants-screen');
      expect(byId('want-row-${boots.id}'), findsNothing);
      expect(find.text(en.waitRemoved), findsOneWidget);

      await tester.tapId('wants-undo');
      await tester.pumpAndSettle();
      expect(await wants(tester, app), [boots]);
      expect(byId('want-row-${boots.id}'), findsOneWidget);
    });

    testWidgets('Remove by touch: Undo goes after 8 s, and it stays removed '
        '(F-UNDO-1)', (tester) async {
      late Want boots;
      final app = await open(
        tester,
        location: '/me/wants',
        seed: (app) async => boots = await want(app, 'Boots', wait: 7),
      );
      await settle(tester, byId('want-row-${boots.id}'));
      await tester.tapId('want-row-menu-${boots.id}');
      await tester.tapId('want-remove-${boots.id}');
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(byId('wants-undo'), findsOneWidget, reason: 'still at 7 s');
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pumpAndSettle();
      expect(byId('wants-undo'), findsNothing);
      expect(await wants(tester, app), isEmpty);
    });

    group('Remove with a keyboard (F-UNDO-1)', () {
      /// The row's menu, then its Remove, by keys.
      Future<void> removeByKeys(WidgetTester tester, Want w) async {
        await tester.pressId('want-row-menu-${w.id}');
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }

      Future<(Want, Want)> two(WidgetTester tester) async {
        late Want boots, lamp;
        await open(
          tester,
          location: '/me/wants',
          seed: (app) async {
            boots = await want(app, 'Boots', wait: 7);
            lamp = await want(app, 'Desk lamp', amount: 4500);
          },
        );
        await settle(tester, byId('want-row-${lamp.id}'));
        double top(Want w) => tester.getTopLeft(byId('want-row-${w.id}')).dy;
        return top(boots) < top(lamp) ? (boots, lamp) : (lamp, boots);
      }

      testWidgets('"Removed" stays, with the focus on Undo; Enter puts it '
          'back, and the focus on its row', (tester) async {
        late Want boots;
        final app = await open(
          tester,
          location: '/me/wants',
          seed: (app) async => boots = await want(app, 'Boots', wait: 7),
        );
        await settle(tester, byId('want-row-${boots.id}'));
        await removeByKeys(tester, boots);
        expect(find.text(en.waitRemoved), findsOneWidget);
        expect(tester.focusIn(byId('wants-undo')), isTrue);
        await tester.pump(const Duration(minutes: 1));
        await tester.pumpAndSettle();
        expect(byId('wants-undo'), findsOneWidget, reason: 'no time limit');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(await wants(tester, app), [boots]);
        expect(tester.focusIn(byId('want-row-${boots.id}')), isTrue);
      });

      testWidgets('for a screen reader too, the focused Undo is one node: '
          'wants-undo, a button saying "Undo", focused (UT-3)', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        late Want boots;
        await open(
          tester,
          location: '/me/wants',
          seed: (app) async => boots = await want(app, 'Boots', wait: 7),
        );
        await settle(tester, byId('want-row-${boots.id}'));
        await removeByKeys(tester, boots);
        expect(find.text(en.waitRemoved), findsOneWidget);
        // The focus, found by the widget, not by its semantics.
        final button = find.ancestor(
          of: find.text(en.undo),
          matching: find.byType(TextButton),
        );
        expect(tester.focusIn(button), isTrue);
        // The node the platform gets: one, not merged into another.
        final nodes = find.semantics
            .byPredicate(
              (n) =>
                  !n.isMergedIntoParent &&
                  n.getSemanticsData().identifier == 'wants-undo',
            )
            .evaluate()
            .toList();
        expect(nodes, hasLength(1));
        final undo = nodes.single.getSemanticsData();
        expect(undo.label, en.undo);
        expect(undo.flagsCollection.isButton, isTrue);
        expect(undo.flagsCollection.isFocused, Tristate.isTrue);
        expect(undo.hasAction(SemanticsAction.tap), isTrue);
        semantics.dispose();
      });

      testWidgets('Escape: the focus on the row now in its place', (
        tester,
      ) async {
        final (top, below) = await two(tester);
        await removeByKeys(tester, top);
        expect(find.text(en.waitRemoved), findsOneWidget);
        expect(tester.focusIn(byId('wants-undo')), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text(en.waitRemoved), findsNothing);
        expect(tester.focusIn(byId('want-row-${below.id}')), isTrue);
      });

      testWidgets('Escape after the last row: the focus on the one above', (
        tester,
      ) async {
        final (top, below) = await two(tester);
        await removeByKeys(tester, below);
        expect(find.text(en.waitRemoved), findsOneWidget);
        expect(tester.focusIn(byId('wants-undo')), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(tester.focusIn(byId('want-row-${top.id}')), isTrue);
      });

      testWidgets('Escape after the only row: the focus on Add something', (
        tester,
      ) async {
        late Want boots;
        await open(
          tester,
          location: '/me/wants',
          seed: (app) async => boots = await want(app, 'Boots', wait: 7),
        );
        await settle(tester, byId('want-row-${boots.id}'));
        await removeByKeys(tester, boots);
        expect(find.text(en.waitRemoved), findsOneWidget);
        expect(tester.focusIn(byId('wants-undo')), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(tester.focusIn(byId('wants-add')), isTrue);
      });
    });

    testWidgets('for a screen reader, the row and its menu are two stops: the '
        'row says the want and opens it; the menu is a button of its own', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      late Want boots;
      await open(
        tester,
        location: '/me/wants',
        seed: (app) async =>
            boots = await want(app, 'Boots', amount: 120000, wait: 7),
      );
      await settle(tester, byId('want-row-${boots.id}'));

      /// The node the platform gets for [id]: one, not merged into another.
      /// Its data, as sent: a TestId's id sits on a node merged into it.
      SemanticsFinder stop(String id) => find.semantics.byPredicate(
        (n) => !n.isMergedIntoParent && n.getSemanticsData().identifier == id,
      );
      SemanticsData only(String id) {
        final nodes = stop(id).evaluate().toList();
        expect(nodes, hasLength(1), reason: id);
        return nodes.single.getSemanticsData();
      }

      final row = only('want-row-${boots.id}');
      expect(row.label, startsWith('Boots\n'));
      expect(row.label, contains(thb(120000)));
      expect(row.flagsCollection.isButton, isTrue);
      expect(row.hasAction(SemanticsAction.tap), isTrue);
      expect(row.tooltip, isEmpty, reason: "the menu's isn't the row's");

      final menu = only('want-row-menu-${boots.id}');
      expect(menu.flagsCollection.isButton, isTrue);
      expect(menu.hasAction(SemanticsAction.tap), isTrue);
      expect(menu.tooltip, en.waitRemove);

      // Reached through the screen reader's own node: Remove is offered.
      tester.semantics.tap(stop('want-row-menu-${boots.id}'));
      await tester.pumpAndSettle();
      expect(byId('want-remove-${boots.id}'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('answered early from the list: let go, and said so', (
      tester,
    ) async {
      late Want boots;
      final app = await open(
        tester,
        location: '/me/wants',
        seed: (app) async =>
            boots = await want(app, 'Boots', amount: 120000, wait: 7),
      );
      await settle(tester, byId('want-row-${boots.id}'));
      await tester.tapId('want-row-${boots.id}');
      await settle(tester, byId('want-dialog'));
      expect(find.text(en.waitQuestion), findsOneWidget);
      await tester.tapId('want-dialog-let-go');
      await tester.pumpAndSettle();
      final gone = (await wants(tester, app)).single;
      expect(gone.status, WantStatus.letGo);
      expect(gone.decidedOn, '2026-10-02');
      expect(find.text(en.waitLetGoneSnack(thb(120000))), findsOneWidget);
      expect(byId('want-row-${boots.id}'), findsNothing);
    });
  });

  group("Home's card", () {
    testWidgets('only when one is due: its name, "Still want it?", how long; '
        'the two answers at the same weight, "Ask me tomorrow" under them', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await open(
        tester,
        seed: (app) async {
          // Due since yesterday: the one due longest comes first.
          await want(app, 'Boots', amount: 120000, on: '2026-09-30');
          await want(app, 'A red bike');
          // Not due yet: a week's wait.
          await want(app, 'Desk lamp', wait: 7);
        },
      );
      await settle(tester, byId('home-want'));
      expect(textIn('home-want', 'Boots'), findsOneWidget);
      expect(textIn('home-want', 'A red bike'), findsNothing);
      expect(textIn('home-want', 'Desk lamp'), findsNothing);
      expect(textIn('home-want', en.waitQuestion), findsOneWidget);
      expect(textIn('home-want', en.waitAddedAgo(2)), findsOneWidget);
      expect(en.waitAddedAgo(2), 'On your wait list for 2 days.');
      expect(en.waitAddedAgo(1), 'On your wait list since yesterday.');
      expect(
        tester.getSemantics(byId('home-want-name')),
        isSemantics(isHeader: true),
      );
      // The same weight: both outlined, neither filled.
      for (final id in ['home-want-let-go', 'home-want-yes']) {
        expect(
          find.descendant(of: byId(id), matching: find.byType(OutlinedButton)),
          findsOneWidget,
          reason: id,
        );
      }
      expect(
        find.descendant(
          of: byId('home-want-later'),
          matching: find.byType(TextButton),
        ),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(byId('home-want-later')).dy,
        greaterThan(tester.getBottomLeft(byId('home-want-yes')).dy - 1),
        reason: 'under the two answers',
      );
      // "Let it go" first, side by side or stacked (this test's font is
      // wider than the app's; WL4 checks the one line at 360 dp).
      final letGo = tester.getRect(byId('home-want-let-go'));
      final yes = tester.getRect(byId('home-want-yes'));
      expect(
        letGo.right <= yes.left || letGo.bottom <= yes.top,
        isTrue,
        reason: '"Let it go" first: $letGo, $yes',
      );
      // One more is due: a link to the list, before "Ask me tomorrow".
      expect(textIn('home-want', en.waitMore(1)), findsOneWidget);
      final more = tester.getRect(byId('home-want-more'));
      final later = tester.getRect(byId('home-want-later'));
      expect(
        more.right <= later.left || more.bottom <= later.top,
        isTrue,
        reason: 'the link first: $more, $later',
      );
      await tester.tapId('home-want-more');
      await settle(tester, byId('wants-screen'));
      tester.expectScreen('wants-screen');
      semantics.dispose();
    });

    testWidgets('at 320 dp, text x2: stacked, "Let it go" still first', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(320 * 3, 1600 * 3);
      addTearDown(tester.view.reset);
      final app = TestApp();
      await tester.runAsync(app.openJournal);
      await tester.runAsync(() => want(app, 'Boots', amount: 120000));
      await app.pump(tester);
      await tester.pumpAndSettle();
      await tester.revealId('home-want-yes');
      final letGo = tester.getRect(byId('home-want-let-go'));
      final yes = tester.getRect(byId('home-want-yes'));
      expect(letGo.bottom, lessThanOrEqualTo(yes.top), reason: 'stacked, in order');
      expect(letGo.width, moreOrLessEquals(yes.width), reason: 'full width, both');
    });

    testWidgets('none due: no card', (tester) async {
      await open(tester, seed: (app) => want(app, 'Desk lamp', wait: 7));
      await settle(tester, byId('home-week'));
      expect(byId('home-week'), findsOneWidget);
      expect(byId('home-want'), findsNothing);
    });

    testWidgets('"Ask me tomorrow": the card goes; nothing counted or said', (
      tester,
    ) async {
      final app = await open(tester, seed: (app) => want(app, 'Boots'));
      await settle(tester, byId('home-want'));
      await tester.tapId('home-want-later');
      await tester.pumpAndSettle();
      final later = (await wants(tester, app)).single;
      expect(later.status, WantStatus.waiting);
      expect(later.dueOn, '2026-10-03');
      tester.expectScreen('home-screen');
      expect(byId('home-want'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('"Let it go": answered, the amount not spent said; then in '
        'Summary as a line of its own, never in Spent', (tester) async {
      final app = await open(
        tester,
        seed: (app) => want(app, 'Boots', amount: 120000),
      );
      await settle(tester, byId('home-want'));
      await tester.tapId('home-want-let-go');
      await tester.pumpAndSettle();
      expect((await wants(tester, app)).single.status, WantStatus.letGo);
      expect(find.text(en.waitLetGoneSnack(thb(120000))), findsOneWidget);
      expect(byId('home-want'), findsNothing);

      await tester.tapId('tab-summary');
      await settle(tester, byId('sum-let-go'));
      expect(
        textIn('sum-let-go', en.sumLetGo(thb(120000))),
        findsOneWidget,
        reason: 'shown even in a week with nothing noted',
      );
      expect(find.textContaining('1,200'), findsOneWidget,
          reason: 'not in Spent too');
    });

    testWidgets('"Let it go" without an amount: just "Let go."; no Summary '
        'line', (tester) async {
      final app = await open(tester, seed: (app) => want(app, 'A red bike'));
      await settle(tester, byId('home-want'));
      await tester.tapId('home-want-let-go');
      await tester.pumpAndSettle();
      expect((await wants(tester, app)).single.status, WantStatus.letGo);
      expect(find.text(en.waitLetGoneSnackPlain), findsOneWidget);
      await tester.tapId('tab-summary');
      await settle(tester, byId('sum-empty'));
      expect(byId('sum-let-go'), findsNothing);
    });

    testWidgets('"Yes, add it": Add opens filled in; closed unsaved, it '
        'still waits; a saved spend answers it', (tester) async {
      final app = await open(
        tester,
        seed: (app) => want(app, 'Boots', amount: 120000),
      );
      await settle(tester, byId('home-want'));
      await tester.tapId('home-want-yes');
      await settle(tester, byId('add-amount'));
      expect(
        find.descendant(of: byId('add-amount'), matching: find.text('1200.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: byId('add-note'), matching: find.text('Boots')),
        findsOneWidget,
      );
      // Closed without saving: still waiting, still asked.
      await tester.tapId('add-back');
      await tester.pumpAndSettle();
      expect((await wants(tester, app)).single.status, WantStatus.waiting);
      expect(byId('home-want'), findsOneWidget);

      await tester.tapId('home-want-yes');
      await settle(tester, byId('add-amount'));
      await tester.tapId('add-cat-shopping');
      await tester.tapId('add-submit');
      await tester.pumpAndSettle();
      final entries = (await tester.runAsync(app.journal.entries))!;
      final spend = entries.single;
      expect((spend.amountMinor, spend.note), (120000, 'Boots'));
      expect(spend.category, SpendCategory.shopping);
      expect(spend.type, EntryType.spent);
      final added = (await wants(tester, app)).single;
      expect(added.status, WantStatus.added);
      expect(added.entryId, spend.id);
      expect(added.decidedOn, '2026-10-02');
      expect(byId('home-want'), findsNothing);
    });
  });

  testWidgets('the monthly letter says what was let go last month', (
    tester,
  ) async {
    // 08:30 on 2 November in Bangkok: October's letter.
    final app = TestApp(
      clock: MovableClock(DateTime.utc(2026, 11, 2, 1, 30)),
      letters: true,
    );
    await open(
      tester,
      app: app,
      seed: (app) async {
        await app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: 1000,
          currency: 'THB',
          localDate: '2026-10-10',
          category: SpendCategory.food,
        );
        final boots = await want(app, 'Boots', amount: 50000, on: '2026-10-12');
        await app.journal.letWantGo(boots.id, today: '2026-10-14');
        // Let go in November: next month's letter.
        final bike = await want(app, 'A bike', amount: 900000, on: '2026-10-30');
        await app.journal.letWantGo(bike.id, today: '2026-11-01');
      },
    );
    await settle(tester, byId('home-letter'));
    await tester.revealId('home-letter-let-go');
    expect(
      textIn('home-letter-let-go', en.letterLetGo(thb(50000))),
      findsOneWidget,
    );
  });
}
