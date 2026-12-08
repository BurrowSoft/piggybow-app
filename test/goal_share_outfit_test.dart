import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/features/pig/pig_view.dart';
import 'package:piggybow/features/plus/fake_plus_store.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';
import 'package:piggybow/features/plus/plus_store.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';

import 'helpers.dart';

/// Decision 131 (feature 46): the share cards show the pig's outfit, since
/// the pig is the person's. A reached goal's card (feature 38) wears the
/// outfit chosen while Plus is on; with Plus off, or None chosen, its pig is
/// the plain one, as everywhere else.
void main() {
  const owned = PlusProof(token: 't1', productId: plusPlayProductId);

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// A build with Plus, on or not, [outfit] chosen; "Bike" reached today
  /// by two saves (tests run on Friday 2 October 2026 in Bangkok), its
  /// page open.
  Future<void> open(
    WidgetTester tester, {
    required bool plusOn,
    String? outfit,
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final store = FakePlusStore()..owns = plusOn ? const [owned] : const [];
    final app = TestApp(
      config: const AppConfig(flavor: Flavor.staging, plusEnabled: true),
      plus: PlusEntitlement(
        store: store,
        hint: MemoryPlusHint(),
        clock: testClock,
      ),
    );
    if (outfit != null) await app.prefs.setOutfit(outfit);
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() async {
      final t = DateTime.utc(2026, 9, 1);
      await app.journal.putGoal(
        Goal(
          id: 'g1',
          name: 'Bike',
          targetMinor: 100000,
          createdAt: t,
          updatedAt: t,
          status: GoalStatus.active,
        ),
      );
      for (final (day, minor) in [('2026-10-01', 60000), ('2026-10-02', 50000)]) {
        await app.journal.addEntry(
          type: EntryType.saved,
          amountMinor: minor,
          currency: 'THB',
          localDate: day,
          goalId: 'g1',
        );
      }
    });
    await app.pump(tester, location: '/me/reached/g1');
    await tester.pumpAndSettle();
    await settle(tester, byId('goal-share'));
    await tester.tapId('goal-share');
    await settle(tester, byId('goal-share-card'));
    tester.expectScreen('goal-share-screen');
  }

  Finder onCard(Finder f) =>
      find.descendant(of: byId('goal-share-card'), matching: f);

  Finder layer(String id) => find.byKey(ValueKey('pig-outfit-$id'));

  Finder anyLayer() => find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('pig-outfit-'),
  );

  testWidgets("Plus on, the scarf chosen: the card's pig wears it", (
    tester,
  ) async {
    await open(tester, plusOn: true, outfit: 'scarf');
    expect(onCard(find.byType(PigView)), findsOneWidget);
    expect(onCard(layer('scarf')), findsOneWidget);
    expect(onCard(anyLayer()), findsOneWidget);
  });

  testWidgets('Plus off, the scarf still chosen: the plain pig on the card', (
    tester,
  ) async {
    await open(tester, plusOn: false, outfit: 'scarf');
    expect(onCard(find.byType(PigView)), findsOneWidget);
    expect(onCard(anyLayer()), findsNothing);
  });

  testWidgets('Plus on, None chosen: the plain pig on the card', (
    tester,
  ) async {
    await open(tester, plusOn: true);
    expect(onCard(find.byType(PigView)), findsOneWidget);
    expect(onCard(anyLayer()), findsNothing);
  });
}
