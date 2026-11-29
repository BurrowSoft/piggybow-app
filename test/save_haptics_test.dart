import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/features/add/save_haptics.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';

import 'helpers.dart';

/// Feature 34, light haptics: a light tap once Add or Save changes has
/// saved; a medium one when the save colored in a band of its goal's
/// rainbow or reached the goal; none for anything refused or deleted. Read
/// off the platform channel (HapticFeedback.vibrate), which follows the
/// phone's own touch-feedback setting.
void main() {
  const light = 'HapticFeedbackType.lightImpact';
  const medium = 'HapticFeedbackType.mediumImpact';
  final t = DateTime.utc(2026, 9, 20);

  /// Bike, ฿10.00 (1,000 minor units): a band is ฿2.00.
  Goal bike() =>
      Goal(id: 'g1', name: 'Bike', targetMinor: 1000, createdAt: t, updatedAt: t);

  /// Every HapticFeedback.vibrate call, by its type.
  List<String> listen(WidgetTester tester) {
    final felt = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        felt.add('${call.arguments}');
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    return felt;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Future<TestApp> open(
    WidgetTester tester, {
    Future<void> Function(TestApp app)? seed,
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final app = TestApp();
    await tester.runAsync(app.openJournal);
    if (seed != null) await tester.runAsync(() => seed(app));
    await app.pump(tester);
    await settle(tester);
    return app;
  }

  Future<void> save(TestApp app, int minor) => app.journal.addEntry(
    type: EntryType.saved,
    amountMinor: minor,
    currency: 'THB',
    localDate: '2026-10-01',
  );

  Future<void> addSave(WidgetTester tester, String amount) async {
    await tester.tapId('home-add');
    await tester.tapId('add-seg-saved');
    await tester.enterId('add-amount', amount);
    await tester.tapId('add-submit');
    await settle(tester);
  }

  testWidgets('Add: a light tap once the spend is saved', (tester) async {
    final felt = listen(tester);
    final app = await open(tester);
    await tester.tapId('home-add');
    await tester.enterId('add-amount', '45');
    await tester.tapId('add-cat-food');
    expect(felt, isEmpty, reason: 'nothing before Add');
    await tester.tapId('add-submit');
    await settle(tester);
    expect((await tester.runAsync(app.journal.entries))!, hasLength(1));
    expect(felt, [light]);
  });

  testWidgets('nothing for an Add the sheet refuses', (tester) async {
    final felt = listen(tester);
    await open(tester);
    await tester.tapId('home-add');
    await tester.tapId('add-submit');
    await settle(tester);
    expect(find.text('Enter an amount.'), findsOneWidget);
    expect(felt, isEmpty);
  });

  testWidgets('a save that colors in a band: a medium tap', (tester) async {
    final felt = listen(tester);
    await open(tester, seed: (app) => app.journal.putGoal(bike()));
    await addSave(tester, '2'); // 20 %: band 1
    expect(felt, [medium]);
  });

  testWidgets('a save that fills no new band: a light tap', (tester) async {
    final felt = listen(tester);
    await open(
      tester,
      seed: (app) async {
        await app.journal.putGoal(bike());
        await save(app, 250); // 25 %: band 1 stamped already
      },
    );
    await addSave(tester, '1'); // 35 %
    expect(felt, [light]);
  });

  testWidgets('a save that reaches the goal: a medium tap', (tester) async {
    final felt = listen(tester);
    await open(
      tester,
      seed: (app) async {
        await app.journal.putGoal(bike());
        await save(app, 900); // 90 %: every band but the last
      },
    );
    await addSave(tester, '1'); // 100 %
    expect(felt, [medium]);
  });

  testWidgets('Save changes: a light tap; a save raised into a new band, a '
      'medium one; Delete, none', (tester) async {
    final felt = listen(tester);
    await open(
      tester,
      seed: (app) async {
        await app.journal.putGoal(bike());
        await save(app, 100); // 10 %: no band yet
        await app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: 4500,
          currency: 'THB',
          localDate: '2026-10-01',
          category: SpendCategory.food,
        );
      },
    );
    await tester.tapId('tab-timeline');
    await tester.tapId('tl-row-entry-2');
    await tester.enterId('add-amount', '50');
    await tester.tapId('edit-save');
    await settle(tester);
    expect(felt, [light]);

    await tester.tapId('tl-row-entry-1');
    await tester.enterId('add-amount', '3'); // 30 %: band 1
    await tester.tapId('edit-save');
    await settle(tester);
    expect(felt, [light, medium]);

    await tester.tapId('tl-row-entry-2');
    await tester.tapId('edit-delete');
    await settle(tester);
    expect(felt, [light, medium], reason: 'a delete is no save');
  });

  group('a new stamp', () {
    final at = DateTime.utc(2026, 10, 2);

    test('a band or the reach stamped since, and nothing else', () {
      final before = bike();
      expect(newGoalStamp(before, before), isFalse);
      expect(
        newGoalStamp(
          before,
          before.copyWith(bandReachedAt: [at, null, null, null, null]),
        ),
        isTrue,
      );
      final reached = before.copyWith(
        bandReachedAt: List.filled(5, at),
        reachedAt: at,
        status: GoalStatus.reached,
      );
      expect(newGoalStamp(before, reached), isTrue);
      expect(newGoalStamp(reached, reached), isFalse, reason: 'sticky: once');
      expect(newGoalStamp(null, reached), isFalse);
      expect(newGoalStamp(before, null), isFalse);
    });
  });
}
