// Scrolling a list to a row it hasn't built yet, for the store screenshots
// (store_screenshots_test.dart). Its own widget test is
// test/store_shots_scroll_test.dart, which CI runs: the screenshots run only
// on a macOS simulator.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The list of the screen or sheet [within]: its first Scrollable.
Finder listIn(Finder within) =>
    find.descendant(of: within, matching: find.byType(Scrollable)).first;

/// Drags [within]'s list until [target] matches, since a list builds only the
/// rows near the screen. Our own loop, not scrollUntilVisible: a `.first`
/// finder throws while nothing matches yet, and scrollUntilVisible's last
/// step needs exactly one match. Pass [target] without `.first`; once the row
/// exists, its first match is safe to use.
Future<void> reach(WidgetTester tester, Finder target, Finder within) async {
  for (var i = 0; i < 50 && target.evaluate().isEmpty; i++) {
    await tester.drag(listIn(within), const Offset(0, -200));
    await tester.pumpAndSettle();
  }
  expect(target, findsWidgets, reason: 'the row, after scrolling its list');
}
