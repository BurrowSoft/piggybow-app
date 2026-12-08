import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/features/add/entry_sheet.dart';

import 'helpers.dart';

/// With a keyboard, Tab through the Add sheet: each focused item in its
/// list comes fully into view with room around it for its focus ring, so
/// the ring is never cut where the list meets the pinned Add bar (Flutter
/// scrolls a focused item only to the list's edge).
void main() {
  testWidgets('Tab through the Add sheet: every focused item fully in the list, with room for its ring', (tester) async {
    tester.view.devicePixelRatio = 3;
    // A short phone, so most of the sheet is below its fold.
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    addTearDown(tester.view.reset);
    final app = TestApp();
    await app.pump(tester);
    await tester.tapId('tab-timeline');
    await tester.tapId('tl-empty-add');
    final list = find.descendant(of: find.byType(EntrySheet), matching: find.byType(Scrollable)).first;
    final view = tester.getRect(list);
    const room = 4.0;
    var scrolledTo = 0;
    for (var i = 0; i < 40; i++) {
      final before = tester.state<ScrollableState>(list).position.pixels;
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final focus = FocusManager.instance.primaryFocus;
      final focused = focus?.context;
      if (focused == null) continue;
      final item = find.byElementPredicate((e) => e == focused);
      if (find.descendant(of: list, matching: item).evaluate().isEmpty) continue;
      if (tester.state<ScrollableState>(list).position.pixels != before) scrolledTo++;
      final r = tester.getRect(item);
      final where = '${focus!.debugLabel ?? focused.widget.runtimeType} at ${r.top}–${r.bottom}, list ${view.top}–${view.bottom}';
      expect(r.top, greaterThanOrEqualTo(view.top + room - 0.5), reason: '$where: room above');
      expect(r.bottom, lessThanOrEqualTo(view.bottom - room + 0.5), reason: '$where: room below');
    }
    expect(scrolledTo, greaterThan(2), reason: 'the list scrolled to reach several items');
  });
}
