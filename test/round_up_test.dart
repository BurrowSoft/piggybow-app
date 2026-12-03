import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/backup/backup_snapshot.dart';
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/data/models.dart' show ReminderTime;
import 'package:piggybow/features/add/added_snack.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/money/money.dart';
import 'package:sembast/sembast_memory.dart' show newDatabaseFactoryMemory;

import 'helpers.dart';

/// Feature 28, round-up saves: Me → Money → Round-up saves, off at first,
/// kept in the journal and in a backup. With it on, after a spend with a
/// goal active, "Added" goes on with "Round up and save ฿0.60 toward
/// Bike?" and Save ฿0.60, which saves that to the goal, today, in the home
/// currency; abroad, the spend's home amount rounds up. Nothing with the
/// switch off, with no goal, for a round amount, after a save, an edit or
/// Add again.
void main() {
  test('"Added." leading the offer is "Added" with a full stop, in every '
      'language', () {
    for (final lang in const ['en', 'de', 'es', 'fr', 'pt']) {
      final arb =
          jsonDecode(File('lib/l10n/app_$lang.arb').readAsStringSync())
              as Map<String, Object?>;
      expect(arb['addedSnackLead'], '${arb['addedSnack']}.', reason: lang);
    }
  });

  // Tests run on Friday 2 October 2026, 08:30 in Bangkok; the journal is
  // in baht.
  String thb(int minor) => formatMoney(minor, 'THB', 'en_US');
  String offerLine(int minor, String goal) =>
      'Round up and save ${thb(minor)} toward $goal?';

  Goal goal(String id, String name, {int day = 20}) => Goal(
    id: id,
    name: name,
    targetMinor: 1000000,
    createdAt: DateTime.utc(2026, 9, day),
    updatedAt: DateTime.utc(2026, 9, day),
  );

  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Piggybow',
      packageName: 'com.burrowsoft.piggybow',
      version: '0.1.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  /// Pumps until [f] finds something (the journal answers over a few frames).
  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// The app on a tall phone (every row built), Round-up saves [on] and
  /// [goals] active, at [location].
  Future<TestApp> open(
    WidgetTester tester, {
    bool on = true,
    List<Goal> goals = const [],
    Future<void> Function(TestApp)? seed,
    String location = '/home',
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final app = TestApp();
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() async {
      if (on) await app.journal.setRoundUpOn(true);
      for (final g in goals) {
        await app.journal.putGoal(g, allowAnother: true);
      }
      if (seed != null) await seed(app);
    });
    await app.pump(tester, location: location);
    await settle(
      tester,
      byId(location == '/home' ? 'home-idea' : 'me-happy'),
    );
    return app;
  }

  /// Home's + → [amount] → Food → Add, until its snack bar is up ("Added",
  /// or "Added." leading the offer).
  Future<void> addSpend(WidgetTester tester, String amount) async {
    await tester.tapId('home-add');
    await tester.enterId('add-amount', amount);
    await tester.tapId('add-cat-food');
    await tester.tapId('add-submit');
    await settle(tester, find.byType(SnackBar));
  }

  Future<List<Entry>> saves(WidgetTester tester, TestApp app) async => [
    for (final e in (await tester.runAsync(app.journal.entries))!)
      if (e.type == EntryType.saved) e,
  ];

  /// "Added" up, alone: no offer and no Save button.
  void expectAddedAlone({String? reason}) {
    expect(find.text('Added'), findsOneWidget, reason: reason);
    expect(find.textContaining('Round up and save'), findsNothing, reason: reason);
    expect(byId('added-round-up-save'), findsNothing, reason: reason);
  }

  group('the offer', () {
    testWidgets(
      'on, with a goal: "Added" goes on with the offer, and Save ฿0.60 '
      'saves it to the goal, today',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final app = await open(tester, goals: [goal('g1', 'Bike')]);
        await addSpend(tester, '120.40');

        // One snack bar: "Added.", a sentence of its own, the offer under
        // it, and its button.
        final snack = find.byType(SnackBar);
        expect(snack, findsOneWidget);
        expect(
          find.descendant(of: snack, matching: find.text('Added.')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: snack, matching: find.text('Added')),
          findsNothing,
          reason: 'not run on into the offer',
        );
        expect(
          find.descendant(of: snack, matching: find.text(offerLine(60, 'Bike'))),
          findsOneWidget,
        );
        expect(
          find.descendant(of: snack, matching: find.text('Save ${thb(60)}')),
          findsOneWidget,
        );
        expect(byId('added-round-up-save'), findsOneWidget);
        // Read out with "Added", as the snack bar's one live region.
        expect(
          tester.getSemantics(find.text(offerLine(60, 'Bike'))),
          isSemantics(isLiveRegion: true),
        );
        // The button under the offer, not beside it.
        expect(
          tester.getRect(byId('added-round-up-save')).top,
          greaterThanOrEqualTo(
            tester.getRect(find.text(offerLine(60, 'Bike'))).bottom,
          ),
        );
        expect(await saves(tester, app), isEmpty, reason: 'nothing until Save');

        await tester.tapId('added-round-up-save');
        await settle(tester, find.text('Into the rainbow it goes!'));
        expect(find.byType(SnackBar), findsNothing, reason: 'put away');
        final save = (await saves(tester, app)).single;
        expect(
          (save.amountMinor, save.currency, save.goalId, save.localDate),
          (60, 'THB', 'g1', '2026-10-02'),
        );
        expect((save.feeling, save.note, save.auto, save.rate), (
          null,
          '',
          false,
          null,
        ));
        final bike = (await tester.runAsync(() => app.journal.goal('g1')))!;
        expect(await tester.runAsync(() => app.journal.goalProgress(bike)), 60);
        semantics.dispose();
      },
    );

    testWidgets('Save is a real button under the offer, which takes the full '
        'width; with a screen reader on, it waits', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final semantics = tester.ensureSemantics();
      final app = await open(tester, goals: [goal('g1', 'Bike')]);
      await addSpend(tester, '120.40');

      final save = find.ancestor(
        of: find.text('Save ${thb(60)}'),
        matching: find.byType(TextButton),
      );
      expect(save, findsOneWidget);
      expect(
        tester.getSemantics(save),
        isSemantics(
          label: 'Save ${thb(60)}',
          isButton: true,
          hasTapAction: true,
          isFocusable: true,
          hasEnabledState: true,
          isEnabled: true,
        ),
      );
      final size = tester.getSize(save);
      expect(size.height, greaterThanOrEqualTo(48), reason: 'a 48 dp target');
      expect(size.width, greaterThanOrEqualTo(48), reason: 'a 48 dp target');
      // The offer's line spans the snack bar, never 60% of it beside an
      // empty space kept for the button.
      final snack = tester.getRect(find.byType(SnackBar));
      final offer = tester.getRect(find.text(offerLine(60, 'Bike')));
      expect(offer.width, greaterThan(snack.width * 0.8));

      // No time limit with a screen reader on.
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(save, findsOneWidget, reason: 'no time limit');
      await tester.tap(save);
      await settle(tester, find.text('Into the rainbow it goes!'));
      expect(find.byType(SnackBar), findsNothing, reason: 'put away');
      expect((await saves(tester, app)).single.amountMinor, 60);
      semantics.dispose();
    });

    testWidgets('by touch, the offer goes after 8 s, and nothing is saved '
        '(F-UNDO-1)', (tester) async {
      final app = await open(tester, goals: [goal('g1', 'Bike')]);
      await addSpend(tester, '120.40');
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(byId('added-round-up-save'), findsOneWidget, reason: 'at 7 s');
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pumpAndSettle();
      expect(byId('added-round-up-save'), findsNothing);
      expect(await saves(tester, app), isEmpty);
    });

    group('with a keyboard (F-UNDO-1)', () {
      Future<void> addByKeys(WidgetTester tester) async {
        await tester.pressId('home-add');
        await tester.enterId('add-amount', '120.40');
        await tester.tapId('add-cat-food');
        await tester.pressId('add-submit');
        await settle(tester, byId('added-round-up-save'));
      }

      testWidgets('the offer stays, with the focus on Save; Enter saves, and '
          'the focus goes back on Add', (tester) async {
        final app = await open(tester, goals: [goal('g1', 'Bike')]);
        await addByKeys(tester);
        expect(tester.focusIn(byId('added-round-up-save')), isTrue);
        await tester.pump(const Duration(minutes: 1));
        await tester.pumpAndSettle();
        expect(byId('added-round-up-save'), findsOneWidget, reason: 'stays');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(tester, find.text('Into the rainbow it goes!'));
        expect((await saves(tester, app)).single.amountMinor, 60);
        expect(tester.focusIn(byId('home-add')), isTrue);
      });

      testWidgets('Escape: nothing saved, and the focus back on Add', (
        tester,
      ) async {
        final app = await open(tester, goals: [goal('g1', 'Bike')]);
        await addByKeys(tester);
        expect(byId('added-round-up-save'), findsOneWidget);
        expect(tester.focusIn(byId('added-round-up-save')), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(byId('added-round-up-save'), findsNothing);
        expect(await saves(tester, app), isEmpty);
        expect(tester.focusIn(byId('home-add')), isTrue);
      });
    });

    testWidgets('Save tapped twice while the snack bar goes away: one save', (
      tester,
    ) async {
      final app = await open(tester, goals: [goal('g1', 'Bike')]);
      await addSpend(tester, '120.40');
      final save = find.ancestor(
        of: find.text('Save ${thb(60)}'),
        matching: find.byType(TextButton),
      );
      await tester.tap(save);
      await tester.pump(const Duration(milliseconds: 16));
      // The control: the button is still there to tap a second time.
      expect(save.hitTestable(), findsOneWidget);
      await tester.tap(save, warnIfMissed: false);
      await settle(tester, find.text('Into the rainbow it goes!'));
      expect(await saves(tester, app), hasLength(1), reason: 'never two saves');
      expect((await saves(tester, app)).single.amountMinor, 60);
    });

    testWidgets('off at first: a spend with a goal active says only "Added"', (
      tester,
    ) async {
      final app = await open(tester, on: false, goals: [goal('g1', 'Bike')]);
      expect(await tester.runAsync(app.journal.roundUpOn), isFalse);
      await addSpend(tester, '120.40');
      expectAddedAlone();
    });

    testWidgets('on, with no goal: only "Added"', (tester) async {
      await open(tester);
      await addSpend(tester, '120.40');
      expectAddedAlone();
    });

    testWidgets('a round amount: nothing to round up, only "Added"', (
      tester,
    ) async {
      await open(tester, goals: [goal('g1', 'Bike')]);
      await addSpend(tester, '120');
      expectAddedAlone();
    });

    testWidgets("abroad: the spend's home amount rounds up, in baht", (
      tester,
    ) async {
      final app = await open(tester, goals: [goal('g1', 'Bike')]);
      await tester.tapId('home-add');
      await tester.tapId('add-currency');
      tester.expectScreen('currency-screen');
      await tester.tapId('currency-EUR');
      await tester.enterId('add-amount', '12.34');
      await tester.enterId('add-rate', '39.12');
      await tester.tapId('add-cat-food');
      await tester.tapId('add-submit');
      // EUR 12.34 at 39.12 is ฿482.74 at home: ฿0.26 up to ฿483.00.
      await settle(tester, find.text(offerLine(26, 'Bike')));
      expect(find.text('Save ${thb(26)}'), findsOneWidget);
      await tester.tapId('added-round-up-save');
      final save = (await saves(tester, app)).single;
      expect(
        (save.amountMinor, save.currency, save.rate, save.goalId),
        (26, 'THB', null, 'g1'),
        reason: 'saved in the home currency',
      );
    });

    testWidgets(
      'with several goals (Plus): the goal a save goes to by default, the '
      'one last saved to, is named, and the round-up goes there',
      (tester) async {
        final app = await open(
          tester,
          goals: [goal('g1', 'Bike'), goal('g2', 'Trip', day: 25)],
          seed: (app) => app.journal.addEntry(
            type: EntryType.saved,
            amountMinor: 100,
            currency: 'THB',
            localDate: '2026-10-01',
            goalId: 'g2',
          ),
        );
        await addSpend(tester, '45.50');
        expect(find.text(offerLine(50, 'Trip')), findsOneWidget);
        await tester.tapId('added-round-up-save');
        final rounded = (await saves(tester, app)).firstWhere(
          (e) => e.amountMinor == 50,
        );
        expect(rounded.goalId, 'g2');
      },
    );

    testWidgets('a save offers nothing: only "Added"', (tester) async {
      final app = await open(tester, goals: [goal('g1', 'Bike')]);
      await tester.tapId('home-add');
      await tester.tapId('add-seg-saved');
      await tester.enterId('add-amount', '12.40');
      await tester.tapId('add-submit');
      await settle(tester, find.text('Added'));
      expectAddedAlone();
      expect((await saves(tester, app)).single.amountMinor, 1240);
    });

    testWidgets('an edit and Add again today offer nothing', (tester) async {
      final app = await open(
        tester,
        goals: [goal('g1', 'Bike')],
        seed: (app) => app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: 4550,
          currency: 'THB',
          localDate: '2026-10-01',
          category: SpendCategory.food,
          note: 'Lunch',
        ),
      );
      await tester.tapId('tab-timeline');
      tester.expectScreen('timeline-screen');

      await tester.tapId('tl-row-entry-1');
      await tester.enterId('add-amount', '45.60');
      await tester.tapId('edit-save');
      await settle(tester, byId('tl-row-entry-1'));
      expect(find.text('Added'), findsNothing, reason: 'an edit says nothing');
      expect(find.textContaining('Round up and save'), findsNothing);

      await tester.longPress(byId('tl-row-entry-1'));
      await tester.pumpAndSettle();
      await tester.tapId('tl-repeat');
      await settle(tester, find.text('Added again for today'));
      expect(find.textContaining('Round up and save'), findsNothing);
      expect(byId('added-round-up-save'), findsNothing);
      expect(await saves(tester, app), isEmpty);
    });
  });

  group('Save', () {
    test('a save of the round-up to the goal the offer names, today, in the '
        'home currency, with no feeling or note', () async {
      final app = TestApp();
      await app.openJournal();
      addTearDown(app.journal.close);
      await app.journal.setRoundUpOn(true);
      await app.journal.putGoal(goal('g1', 'Bike'), allowAnother: true);
      await app.journal.putGoal(goal('g2', 'Trip', day: 25), allowAnother: true);
      final spend = await app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 4540,
        currency: 'THB',
        localDate: '2026-10-01',
        category: SpendCategory.food,
        feeling: Feeling.worthIt,
      );
      final offer = (await roundUpOfferFor(app.journal, spend))!;
      expect(
        (offer.goal.id, offer.amountMinor, offer.currency),
        ('g1', 60, 'THB'),
        reason: 'no saves yet: the oldest goal',
      );
      // Meanwhile another goal becomes the default: the save still goes to
      // the one the offer named.
      await app.journal.addEntry(
        type: EntryType.saved,
        amountMinor: 100,
        currency: 'THB',
        localDate: '2026-10-02',
        goalId: 'g2',
      );
      expect((await app.journal.activeGoal())!.id, 'g2');
      final save = await saveRoundUp(app.services, offer);
      expect(
        (save.type, save.amountMinor, save.currency, save.goalId),
        (EntryType.saved, 60, 'THB', 'g1'),
      );
      expect(
        (save.localDate, save.feeling, save.note, save.auto, save.repeatId),
        ('2026-10-02', null, '', false, null),
        reason: "today, though the spend was yesterday's",
      );
      expect(await app.journal.entry(save.id), save, reason: 'stored');
    });

    test('with the switch off, or after a save, nothing is offered', () async {
      final app = TestApp();
      await app.openJournal();
      addTearDown(app.journal.close);
      await app.journal.putGoal(goal('g1', 'Bike'));
      final spend = await app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 4540,
        currency: 'THB',
        localDate: '2026-10-02',
        category: SpendCategory.food,
      );
      expect(await roundUpOfferFor(app.journal, spend), isNull);
      await app.journal.setRoundUpOn(true);
      expect((await roundUpOfferFor(app.journal, spend))!.amountMinor, 60);
      final save = await app.journal.addEntry(
        type: EntryType.saved,
        amountMinor: 4540,
        currency: 'THB',
        localDate: '2026-10-02',
      );
      expect(await roundUpOfferFor(app.journal, save), isNull);
    });
  });

  group('the switch', () {
    testWidgets(
      'Me → Money → Round-up saves: off at first, a tap turns it on in the '
      'journal, another off',
      (tester) async {
        final app = await open(tester, on: false, location: '/me');
        final toggle = find.descendant(
          of: byId('me-round-up'),
          matching: find.byType(SwitchListTile),
        );
        expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
        expect(
          find.descendant(
            of: byId('me-round-up'),
            matching: find.text(
              'After a spend, offer to round it up and save the difference '
              'toward your goal.',
            ),
          ),
          findsOneWidget,
        );
        await tester.tapId('me-round-up');
        await settle(tester, toggle);
        expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
        expect(await tester.runAsync(app.journal.roundUpOn), isTrue);
        await tester.tapId('me-round-up');
        expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
        expect(await tester.runAsync(app.journal.roundUpOn), isFalse);
      },
    );

    test('kept in the journal, carried by a backup and restored; Delete '
        'everything turns it off', () async {
      final clock = Clock(fixed: DateTime.utc(2026, 10, 2, 1, 30));
      final factory = newDatabaseFactoryMemory();
      final journal = await JournalStore.inMemory(
        clock: clock,
        factory: factory,
      );
      expect(await journal.roundUpOn(), isFalse, reason: 'off at first');
      await journal.setRoundUpOn(true);
      await journal.close();

      // The same journal, opened again.
      final reopened = await JournalStore.inMemory(
        clock: clock,
        factory: factory,
      );
      addTearDown(reopened.close);
      expect(await reopened.roundUpOn(), isTrue);

      // A backup's plaintext, as a file would carry it, restored elsewhere.
      final json = jsonDecode(
        jsonEncode(
          BackupSnapshot(
            journal: await reopened.snapshot(),
            prefs: const PrefsSnapshot(
              localeCode: null,
              appearance: null,
              palette: null,
              reminderTime: ReminderTime(20, 0),
              reminderWasOn: false,
            ),
          ).toJson(),
        ),
      );
      final back = BackupSnapshot.fromJson(json);
      expect(back.journal.settings['round_up_on'], isTrue);
      final other = await JournalStore.inMemory(clock: clock);
      addTearDown(other.close);
      expect(await other.roundUpOn(), isFalse);
      await other.replaceWith(back.journal);
      expect(await other.roundUpOn(), isTrue);

      // Anything but a flag is refused.
      expect(
        () => JournalStore.checkSnapshot(
          const JournalSnapshot(
            entries: {},
            goals: {},
            settings: {'round_up_on': 'yes'},
          ),
        ),
        throwsFormatException,
      );

      await reopened.wipe();
      expect(await reopened.roundUpOn(), isFalse);
    });
  });
}
