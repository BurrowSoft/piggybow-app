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

  SemanticsData wait(WidgetTester tester) =>
      tester.getSemantics(byId('add-wait-instead')).getSemanticsData();

  void expectOff(WidgetTester tester, String why) {
    expect(wait(tester).flagsCollection.isEnabled, Tristate.isFalse,
        reason: why);
    expect(wait(tester).hasAction(SemanticsAction.tap), isFalse, reason: why);
  }

  void expectOn(WidgetTester tester, String why) {
    expect(wait(tester).flagsCollection.isEnabled, Tristate.isTrue,
        reason: why);
    expect(wait(tester).hasAction(SemanticsAction.tap), isTrue, reason: why);
  }

  Future<List<Want>> wants(WidgetTester tester, TestApp app) async =>
      (await tester.runAsync(app.journal.wants))!;

  Future<List<Entry>> entries(WidgetTester tester, TestApp app) async =>
      (await tester.runAsync(app.journal.entries))!;

  testWidgets('shown under Add for a new spend, as a text button', (
    tester,
  ) async {
    await openAdd(tester);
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
      greaterThanOrEqualTo(tester.getRect(byId('add-submit')).bottom),
      reason: 'under Add',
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
    expect(byId('add-wait-instead'), findsOneWidget, reason: 'a new spend');
    await tester.tapId('add-seg-saved');
    expect(byId('add-submit'), findsOneWidget);
    expect(byId('add-wait-instead'), findsNothing, reason: 'a save');
    await tester.tapId('add-seg-spent');
    expect(byId('add-wait-instead'), findsOneWidget, reason: 'a spend again');

    await tester.enterId('add-amount', '120');
    await sheetTap(tester, 'add-cat-food');
    await sheetTap(tester, 'add-repeat');
    await tester.tap(byId('repeat-choice-weekly'));
    await tester.pumpAndSettle();
    expect(byId('add-wait-instead'), findsNothing, reason: 'Repeat on');

    // Closed without adding; then an entry opened to edit.
    await tester.tapId('add-back');
    await tester.pumpAndSettle();
    final saved = (await entries(tester, app)).single;
    await tester.tapId('tab-timeline');
    await tester.tapId('tl-row-${saved.id}');
    expect(byId('edit-save'), findsOneWidget);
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
    expect(byId('add-submit'), findsOneWidget);
    expect(byId('add-wait-instead'), findsNothing);
  });

  testWidgets(
    'off until there is a name and an amount or a note; a bad amount turns '
    'it off',
    (tester) async {
      await openAdd(tester);
      expectOff(tester, 'nothing typed');

      await tester.enterId('add-amount', '120');
      expectOff(tester, 'an amount, but no category and no note: no name');
      await sheetTap(tester, 'add-cat-food');
      expectOn(tester, 'an amount and a category');

      await tester.enterId('add-amount', '0');
      expectOff(tester, 'zero, no note');
      await tester.enterId('add-amount', '12..5');
      expectOff(tester, 'an amount Add would refuse');
      await tester.enterId('add-amount', '9999999999999');
      expectOff(tester, 'too big');

      await tester.enterId('add-amount', '');
      expectOff(tester, 'no amount, no note');
      await note(tester, 'Headphones');
      expectOn(tester, 'a note, no amount');
      await tester.enterId('add-amount', '0');
      expectOff(tester, 'a note, but an amount Add would refuse');
    },
  );

  testWidgets(
    'a tap: on the wait list for a day, named by the note, the amount kept; '
    'nothing in the journal; Undo takes it off again',
    (tester) async {
      final app = await openAdd(tester);
      await tester.enterId('add-amount', '1290');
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
      await tester.enterId('add-amount', '40');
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
