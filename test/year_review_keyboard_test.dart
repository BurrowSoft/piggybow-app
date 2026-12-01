import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/semantics_id.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/router.dart';

import 'helpers.dart';

/// Year in review with a keyboard or a D-pad: Tab reaches the arrows under
/// the cards; Enter or Space on → goes through every card, on ← goes back;
/// Done on the last card and × on any card leave. (Where the focus goes
/// when → turns off on the last card, and what the arrow keys do, are
/// logged as "yir keyboard:" lines.)
void main() {
  /// 08:30 on 2 December 2026 in Bangkok.
  final december = DateTime.utc(2026, 12, 2, 1, 30);

  /// Year in review with four cards: the first, the things noted, what was
  /// put aside and the thanks.
  Future<void> open(WidgetTester tester) async {
    final app = TestApp(clock: MovableClock(december));
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() async {
      for (var d = 1; d <= 10; d++) {
        await app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: 1000,
          currency: 'THB',
          localDate: '2026-06-${'$d'.padLeft(2, '0')}',
          category: SpendCategory.food,
        );
      }
      await app.journal.addEntry(
        type: EntryType.saved,
        amountMinor: 50000,
        currency: 'THB',
        localDate: '2026-06-20',
        noGoal: true,
      );
    });
    await app.pump(tester, location: ReviewRoutes.review);
    for (var i = 0; i < 40 && byId('yir-card-intro').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// The test id around what has the keyboard focus, if any.
  String? focused() => FocusManager.instance.primaryFocus?.context
      ?.findAncestorWidgetOfExactType<TestId>()
      ?.id;

  /// The card on screen.
  String? card() {
    final cards = find.bySemanticsIdentifier(RegExp('^yir-card-')).evaluate();
    return cards.isEmpty ? null : (cards.first.widget as Semantics).properties.identifier;
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  /// Tab until [id] has the focus (at most a dozen presses).
  Future<void> tabTo(WidgetTester tester, String id) async {
    final seen = <String?>[];
    for (var i = 0; i < 12 && focused() != id; i++) {
      await press(tester, LogicalKeyboardKey.tab);
      seen.add(focused());
    }
    expect(focused(), id, reason: 'Tab reaches $id; on the way: $seen');
  }

  testWidgets('Tab to →, then Enter or Space: every card; then Done leaves', (tester) async {
    await open(tester);
    await tabTo(tester, 'yir-next');
    await press(tester, LogicalKeyboardKey.enter);
    expect(byId('yir-card-noted'), findsOneWidget);
    expect(focused(), 'yir-next', reason: 'the focus stays on →');
    await press(tester, LogicalKeyboardKey.space);
    expect(byId('yir-card-saved'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.enter);
    expect(byId('yir-card-thanks'), findsOneWidget);
    debugPrint('yir keyboard: → is off on the last card; the focus is now on ${focused()}');
    await tabTo(tester, 'yir-done');
    await press(tester, LogicalKeyboardKey.enter);
    expect(byId('yir-screen'), findsNothing);
    tester.expectScreen('home-screen');
  });

  testWidgets('← with Enter goes back a card', (tester) async {
    await open(tester);
    await tabTo(tester, 'yir-next');
    await press(tester, LogicalKeyboardKey.enter);
    expect(byId('yir-card-noted'), findsOneWidget);
    await tabTo(tester, 'yir-back');
    await press(tester, LogicalKeyboardKey.enter);
    expect(byId('yir-card-intro'), findsOneWidget);
  });

  testWidgets('× with Enter leaves from the first card', (tester) async {
    await open(tester);
    await tabTo(tester, 'yir-close');
    await press(tester, LogicalKeyboardKey.enter);
    expect(byId('yir-screen'), findsNothing);
    tester.expectScreen('home-screen');
  });

  testWidgets('the arrow keys, logged', (tester) async {
    await open(tester);
    await tabTo(tester, 'yir-next');
    for (final key in [
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
    ]) {
      await press(tester, key);
      debugPrint('yir keyboard: ${key.keyLabel}: focus on ${focused()}, card ${card()}');
    }
    expect(tester.takeException(), isNull);
  });
}
