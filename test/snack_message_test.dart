import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/snack_message.dart';

/// The snack bar message with its button under it: the button acts once
/// only, even when tapped again while the snack bar goes away.
void main() {
  Future<List<int>> show(WidgetTester tester) async {
    final calls = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: SnackMessage(
                    lines: const ['Done.', 'A second line under it.'],
                    action: 'Act',
                    onAction: () => calls.add(1),
                  ),
                ),
              ),
              child: const Text('Show'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    return calls;
  }

  Finder act() =>
      find.ancestor(of: find.text('Act'), matching: find.byType(TextButton));

  testWidgets('a tap, a frame, a tap: it acts once', (tester) async {
    final calls = await show(tester);
    await tester.tap(act());
    await tester.pump(const Duration(milliseconds: 16));
    // The control: the snack bar is still going away, and the button is
    // still there to be tapped, so a second tap does reach it.
    expect(act(), findsOneWidget);
    expect(act().hitTestable(), findsOneWidget);
    await tester.tap(act(), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(calls, [1]);
    expect(find.text('Done.'), findsNothing, reason: 'the snack bar went');
  });

  testWidgets('after its tap the button is off, as a snack bar action is', (
    tester,
  ) async {
    await show(tester);
    expect(tester.widget<TextButton>(act()).onPressed, isNotNull);
    await tester.tap(act());
    await tester.pump();
    expect(tester.widget<TextButton>(act()).onPressed, isNull);
  });
}
