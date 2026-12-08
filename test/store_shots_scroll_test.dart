// The store screenshots' scroll step (integration_test/scroll_to.dart), on
// Linux in CI. The screenshots themselves run only on a macOS simulator, where
// the first two renders failed on a row below the fold of a lazy list.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../integration_test/scroll_to.dart';

void main() {
  // A screen like Me: a ListView of children, which builds only the rows near
  // the screen, each row found by its semantics identifier.
  Future<void> pumpList(WidgetTester tester) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                for (var i = 0; i < 100; i++)
                  SizedBox(
                    height: 100,
                    child: Semantics(identifier: 'row-$i', child: Text('Row $i')),
                  ),
              ],
            ),
          ),
        ),
      );

  testWidgets('reach scrolls a lazy list until a row it had not built exists', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpList(tester);
    // The list is on screen (row 0), and row 80 is not built yet.
    expect(find.bySemanticsIdentifier('row-0'), findsOneWidget);
    final row = find.bySemanticsIdentifier('row-80');
    expect(row, findsNothing, reason: 'row 80 is not built at first');

    await reach(tester, row, find.byType(Scaffold));

    expect(row, findsOneWidget);
    await tester.ensureVisible(row.first);
    await tester.pumpAndSettle();
    expect(tester.getRect(row.first).top, greaterThanOrEqualTo(0));
    semantics.dispose();
  });

  testWidgets('reach fails when the list never builds the row', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpList(tester);
    // Awaited, then checked: reach's drags must finish before the next
    // guarded call (expectLater on its future would overlap them).
    Object? failure;
    try {
      await reach(tester, find.bySemanticsIdentifier('row-500'), find.byType(Scaffold));
    } on TestFailure catch (e) {
      failure = e;
    }
    expect(failure, isA<TestFailure>());
    semantics.dispose();
  });
}
