import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/features/add/entry_sheet.dart';

import 'helpers.dart';

/// The Add sheet's accessibility tree after a dialog over it. The keyboard
/// can finish closing while the Repeat choices are up, and Add, in the bar
/// under the form, moves down with it: its node must move too, or TalkBack's
/// explore by touch finds Add over the note, and a tap on its node misses.
void main() {
  /// Frames, with real time between them, until [f] shows.
  Future<void> waitFor(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 60 && f.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  // The sheet's own list (Home's scrolls behind it).
  Finder sheetList() => find
      .descendant(of: find.byType(EntrySheet), matching: find.byType(Scrollable))
      .first;

  Future<void> sheetTap(WidgetTester tester, String id) async {
    await tester.scrollUntilVisible(byId(id), 100, scrollable: sheetList());
    await tester.pumpAndSettle();
    await tester.tap(byId(id));
    await tester.pumpAndSettle();
  }

  /// Where the accessibility tree has [id], in logical pixels: its node's
  /// rect through each transform up to the root. The topmost transform
  /// carries the pixel ratio, so the walk ends in physical pixels.
  Rect readAt(WidgetTester tester, String id) {
    final node = tester.getSemantics(byId(id));
    var rect = node.rect;
    for (SemanticsNode? n = node; n != null; n = n.parent) {
      final transform = n.transform;
      if (transform != null) rect = MatrixUtils.transformRect(transform, rect);
    }
    final ratio = tester.view.devicePixelRatio;
    return Rect.fromLTRB(
      rect.left / ratio,
      rect.top / ratio,
      rect.right / ratio,
      rect.bottom / ratio,
    );
  }

  testWidgets("the keyboard closes under the Repeat choices: Add's node goes down with Add", (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    addTearDown(tester.view.reset);
    final app = TestApp();
    await tester.runAsync(app.openJournal);
    await app.pump(tester);
    await waitFor(tester, byId('home-screen'));

    // A spend, typed with the keyboard up (300 dp): Add sits above it.
    await tester.tapId('home-add');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
    await tester.pumpAndSettle();
    final aboveKeyboard = tester.getRect(byId('add-submit'));
    await tester.enterId('add-amount', '120');
    await sheetTap(tester, 'add-cat-food');

    // The Repeat row drops the amount's focus and opens the choices at once,
    // so the keyboard finishes closing behind them; then Every week.
    await sheetTap(tester, 'add-repeat');
    expect(byId('repeat-choice-weekly'), findsOneWidget);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    await tester.tap(byId('repeat-choice-weekly'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: byId('add-repeat'), matching: find.text('Every week on Friday')),
      findsOneWidget,
    );

    // Add is drawn 300 dp lower now: the move this test is about.
    expect(
      tester.getRect(byId('add-submit')).top - aboveKeyboard.top,
      moreOrLessEquals(300, epsilon: 1),
    );
    // Each node where its control is drawn. The Repeat row is the control:
    // it's in the list, which has a semantics boundary of its own. Add, in
    // the bar under the list, has only the sheet's.
    for (final id in ['add-repeat', 'add-submit']) {
      final drawn = tester.getRect(byId(id));
      expect(
        readAt(tester, id),
        rectMoreOrLessEquals(drawn, epsilon: 1),
        reason: '$id: the accessibility tree should have it where it is drawn, $drawn',
      );
    }
  });
}
