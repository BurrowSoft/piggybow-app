import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/features/add/entry_sheet.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/money/money.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';
import 'stress.dart';

/// The round-up offer (feature 28) in every layout case: after a spend on
/// Home, "Added", the offer toward a goal with a 40-character name, and its
/// button under it, in whole words, with Home's + above the snack bar. (Me's
/// switch is in me_layout_test.dart's scroll through Me.)
void main() {
  setUpAll(loadAppFonts);
  String usd(int minor) => formatMoney(minor, 'USD', 'en_US');
  final t = DateTime.utc(2026, 9, 20);

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Finder sheetList() => find
      .descendant(
        of: find.byType(EntrySheet),
        matching: find.byType(Scrollable),
      )
      .first;

  /// Home with Round-up saves on and a goal named [goalName]; a $4.40 spend
  /// added with its +, until the offer is up.
  Future<void> openWithOffer(
    WidgetTester tester,
    LayoutCase c, {
    required String goalName,
  }) async {
    setLayout(tester, c);
    final app = TestApp(currency: 'USD')..prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() async {
      await app.journal.setRoundUpOn(true);
      // Home without the reminder's one-time offer.
      await app.journal.answerReminderOffer();
      await app.journal.putGoal(
        Goal(
          id: 'g1',
          name: goalName,
          targetMinor: 50000,
          createdAt: t,
          updatedAt: t,
        ),
      );
    });
    await app.pump(tester);
    await settle(tester, byId('home-add'));
    await tester.tapId('home-add');
    await tester.enterId('add-amount', '4.40');
    // The sheet scrolls to the category, then lets the frame settle: a tap
    // right after a scroll would use the old layout.
    await tester.scrollUntilVisible(
      byId('add-cat-food'),
      120,
      scrollable: sheetList(),
    );
    await tester.pumpAndSettle();
    await tester.tap(byId('add-cat-food'));
    await tester.pumpAndSettle();
    await tester.tapId('add-submit');
    await settle(tester, byId('added-round-up-save'));
  }

  for (final c in layoutCases) {
    testWidgets('RU1 the round-up offer under "Added", toward a long goal '
        'name ($c)', (tester) async {
      await openWithOffer(tester, c, goalName: goal40);
      expect(
        find.text('Round up and save ${usd(60)} toward $goal40?'),
        findsOneWidget,
      );
      expect(find.text('Save ${usd(60)}'), findsOneWidget);
      await expectSoundLayout(tester, reason: 'RU1');
      final snack = tester.getRect(find.byType(SnackBar));
      final add = tester.getRect(byId('home-add'));
      expect(
        snack.bottom,
        lessThanOrEqualTo(add.top + 0.5),
        reason: 'RU1: the snack bar floats above the + ($add, $snack)',
      );
      final save = tester.getRect(byId('added-round-up-save'));
      expect(
        snack.contains(save.center),
        isTrue,
        reason: 'RU1: Save inside the snack bar ($save, $snack)',
      );
    });
  }
}
