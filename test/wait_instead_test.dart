import 'dart:async';
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/features/add/entry_sheet.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/wants/want.dart';

import 'helpers.dart';

/// "Wait a day instead" on the Add sheet: a new spend goes on the wait list
/// for a day, nothing in the journal, with Undo.
void main() {
  group('the name', () {
    test('the note first, then the category', () {
      expect(waitNameFor('Headphones', 'Shopping'), 'Headphones');
      expect(waitNameFor('', 'Shopping'), 'Shopping');
      expect(waitNameFor('  \n ', 'Shopping'), 'Shopping');
      expect(waitNameFor('', null), isNull);
      expect(waitNameFor(' ', ' '), isNull);
    });

    test('line breaks become spaces, runs of spaces one, trimmed', () {
      expect(waitNameFor(' New\nheadphones  for\r\n\nrunning ', null),
          'New headphones for running');
    });

    test('over 40 characters: 39 and "…", never splitting one', () {
      final forty = 'a' * 40;
      expect(waitNameFor(forty, null), forty);
      expect(waitNameFor('a' * 41, null), '${'a' * 39}…');
      // An emoji with a skin tone is one character as the person sees it.
      final name = '${'b' * 38}👍🏽👍🏽👍🏽';
      final cut = waitNameFor(name, null)!;
      expect(cut, '${'b' * 38}👍🏽…');
      expect(cut.characters.length, Want.nameMax);
    });
  });

  Finder sheetList() => find
      .descendant(of: find.byType(EntrySheet), matching: find.byType(Scrollable))
      .first;

  Future<void> sheetTap(WidgetTester tester, String id) async {
    await tester.scrollUntilVisible(byId(id), 100, scrollable: sheetList());
    await tester.pumpAndSettle();
    await tester.tap(byId(id));
    await tester.pumpAndSettle();
  }

  /// Types the note, once scrolled to (the sheet builds it then).
  Future<void> note(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(byId('add-note'), 100, scrollable: sheetList());
    await tester.pumpAndSettle();
    await tester.enterId('add-note', text);
  }

  Future<TestApp> openAdd(
    WidgetTester tester, {
    Future<void> Function(TestApp)? seed,
  }) async {
    final app = TestApp();
    await tester.runAsync(app.openJournal);
    if (seed != null) await tester.runAsync(() => seed(app));
    await app.pump(tester);
    await tester.pumpAndSettle();
    await tester.tapId('home-add');
    await tester.pumpAndSettle();
    return app;
  }

  /// The sheet at its end, where the form's last row is (built then).
  Future<void> toEnd(WidgetTester tester) async {
    final position = tester.state<ScrollableState>(sheetList()).position;
    for (var i = 0; i < 10; i++) {
      final extent = position.maxScrollExtent;
      position.jumpTo(extent);
      await tester.pumpAndSettle();
      if (position.maxScrollExtent == extent) break;
    }
  }

  /// The sheet at its top.
  Future<void> toTop(WidgetTester tester) async {
    tester.state<ScrollableState>(sheetList()).position.jumpTo(0);
    await tester.pumpAndSettle();
  }

  /// Types the amount, at the sheet's top.
  Future<void> amount(WidgetTester tester, String text) async {
    await toTop(tester);
    await tester.enterId('add-amount', text);
  }

  SemanticsData wait(WidgetTester tester) =>
      tester.getSemantics(byId('add-wait-instead')).getSemanticsData();

  Future<void> expectOff(WidgetTester tester, String why) async {
    await toEnd(tester);
    expect(wait(tester).flagsCollection.isEnabled, Tristate.isFalse,
        reason: why);
    expect(wait(tester).hasAction(SemanticsAction.tap), isFalse, reason: why);
  }

  Future<void> expectOn(WidgetTester tester, String why) async {
    await toEnd(tester);
    expect(wait(tester).flagsCollection.isEnabled, Tristate.isTrue,
        reason: why);
    expect(wait(tester).hasAction(SemanticsAction.tap), isTrue, reason: why);
  }

  Future<List<Want>> wants(WidgetTester tester, TestApp app) async =>
      (await tester.runAsync(app.journal.wants))!;

  Future<List<Entry>> entries(WidgetTester tester, TestApp app) async =>
      (await tester.runAsync(app.journal.entries))!;

  testWidgets("shown for a new spend as the form's last row, a text button", (
    tester,
  ) async {
    await openAdd(tester);
    await toEnd(tester);
    expect(byId('add-wait-instead'), findsOneWidget);
    expect(find.text('Wait a day instead'), findsOneWidget);
    expect(
      find.descendant(
        of: byId('add-wait-instead'),
        matching: find.byType(TextButton),
      ),
      findsOneWidget,
    );
    expect(
      tester.getRect(byId('add-wait-instead')).top,
      greaterThanOrEqualTo(tester.getRect(byId('add-repeat')).bottom),
      reason: 'after Repeat',
    );
    expect(
      tester.getRect(byId('add-wait-instead')).bottom,
      lessThanOrEqualTo(tester.getRect(byId('add-submit')).top),
      reason: 'in the form, above Add (which stays alone)',
    );
  });

  testWidgets('hidden for a save, with Repeat on, and when editing', (
    tester,
  ) async {
    final app = await openAdd(
      tester,
      seed: (app) => app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 5000,
        currency: 'THB',
        localDate: '2026-10-01',
        category: SpendCategory.food,
      ),
    );
    await toEnd(tester);
    expect(byId('add-wait-instead'), findsOneWidget, reason: 'a new spend');
    await toTop(tester);
    await tester.tapId('add-seg-saved');
    await toEnd(tester);
    expect(byId('add-repeat'), findsOneWidget, reason: 'the last row before');
    expect(byId('add-wait-instead'), findsNothing, reason: 'a save');
    await toTop(tester);
    await tester.tapId('add-seg-spent');
    await toEnd(tester);
    expect(byId('add-wait-instead'), findsOneWidget, reason: 'a spend again');

    await amount(tester, '120');
    await sheetTap(tester, 'add-cat-food');
    await sheetTap(tester, 'add-repeat');
    await tester.tap(byId('repeat-choice-weekly'));
    await tester.pumpAndSettle();
    await toEnd(tester);
    expect(byId('add-repeat'), findsOneWidget);
    expect(byId('add-wait-instead'), findsNothing, reason: 'Repeat on');

    // Closed without adding; then an entry opened to edit.
    await tester.tapId('add-back');
    await tester.pumpAndSettle();
    final saved = (await entries(tester, app)).single;
    await tester.tapId('tab-timeline');
    await tester.tapId('tl-row-${saved.id}');
    expect(byId('edit-save'), findsOneWidget);
    await toEnd(tester);
    expect(byId('add-wait-instead'), findsNothing, reason: 'editing');
  });

  testWidgets('hidden when the sheet answers a want ("Yes, add it")', (
    tester,
  ) async {
    await openAdd(tester);
    await tester.tapId('add-back');
    await tester.pumpAndSettle();
    unawaited(
      showEntrySheet(tester.element(byId('home-screen')), wantId: 'w1'),
    );
    await tester.pumpAndSettle();
    await toEnd(tester);
    expect(byId('add-repeat'), findsOneWidget);
    expect(byId('add-wait-instead'), findsNothing);
  });

  testWidgets(
    'off until there is a name and an amount or a note; a bad amount turns '
    'it off',
    (tester) async {
      await openAdd(tester);
      await expectOff(tester, 'nothing typed');

      await amount(tester, '120');
      await expectOff(tester, 'an amount, but no category and no note: no name');
      await sheetTap(tester, 'add-cat-food');
      await expectOn(tester, 'an amount and a category');

      await amount(tester, '0');
      await expectOff(tester, 'zero, no note');
      await amount(tester, '12..5');
      await expectOff(tester, 'an amount Add would refuse');
      await amount(tester, '9999999999999');
      await expectOff(tester, 'too big');

      await amount(tester, '');
      await expectOff(tester, 'no amount, no note');
      await note(tester, 'Headphones');
      await expectOn(tester, 'a note, no amount');
      await amount(tester, '0');
      await expectOff(tester, 'a note, but an amount Add would refuse');
    },
  );

  testWidgets(
    'a tap: on the wait list for a day, named by the note, the amount kept; '
    'nothing in the journal; Undo takes it off again',
    (tester) async {
      final app = await openAdd(tester);
      await amount(tester, '1290');
      await sheetTap(tester, 'add-cat-shopping');
      await note(tester, 'New\nheadphones');
      await tester.tapId('add-wait-instead');

      expect(byId('home-screen'), findsOneWidget);
      expect(byId('add-submit'), findsNothing, reason: 'the sheet closed');
      final list = await wants(tester, app);
      expect(list, hasLength(1));
      final want = list.single;
      expect(want.name, 'New headphones');
      expect(want.amountMinor, 129000);
      expect(want.currency, 'THB');
      expect(want.waitDays, 1);
      expect(want.addedOn, '2026-10-02');
      expect(want.dueOn, '2026-10-03');
      expect(want.waiting, isTrue);
      expect(await entries(tester, app), isEmpty, reason: 'not noted');

      expect(find.text("On your wait list. I'll ask you tomorrow."), findsOneWidget);
      await tester.tapId('add-wait-undo');
      expect(await wants(tester, app), isEmpty, reason: 'Undo');
      expect(await entries(tester, app), isEmpty);
      expect(byId('add-submit'), findsNothing, reason: 'the sheet stays shut');
    },
  );

  testWidgets(
    'no note: named by the category; in another currency, no amount',
    (tester) async {
      final app = await openAdd(tester);
      await tester.tapId('add-currency');
      await tester.tapId('currency-EUR');
      await amount(tester, '40');
      await sheetTap(tester, 'add-cat-food');
      await tester.tapId('add-wait-instead');

      final want = (await wants(tester, app)).single;
      expect(want.name, 'Food & drinks');
      expect(want.amountMinor, isNull, reason: 'never converted');
      expect(want.currency, 'THB', reason: 'the home currency');
      expect(await entries(tester, app), isEmpty);
    },
  );
}
