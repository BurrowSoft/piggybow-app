import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/semantics_id.dart';

import 'helpers.dart';
import 'helpers/receipt_fakes.dart';

/// The Add sheet's whole Tab order, top to bottom, then Add: the close
/// button, Spent and Saved, the amount, the currency, each category tile in
/// reading order, the note, the feelings, the day, the photo, Repeat, Add.
/// (add_sheet_tab_keyboard_test pins the part from the note down with the
/// phone's keyboard up.)
void main() {
  /// The id of the control that has the keyboard focus, if any: the
  /// nearest TestId inside it (a segment's id is on its label, below its
  /// focus), else the nearest one around it.
  String? focusedId() {
    final at = FocusManager.instance.primaryFocus?.context;
    if (at == null) return null;
    // Inside, breadth first: the nearest.
    var level = <Element>[];
    at.visitChildElements(level.add);
    while (level.isNotEmpty) {
      for (final e in level) {
        final w = e.widget;
        if (w is TestId) return w.id;
      }
      final next = <Element>[];
      for (final e in level) {
        e.visitChildElements(next.add);
      }
      level = next;
    }
    String? id;
    at.visitAncestorElements((e) {
      final w = e.widget;
      if (w is TestId) id = w.id;
      return id == null;
    });
    return id;
  }

  /// The category tiles' ids, in the sheet's order (row by row).
  List<String> tiles() => [
    for (final e in find
        .byWidgetPredicate((w) => w is TestId && w.id.startsWith('add-cat-'))
        .evaluate())
      (e.widget as TestId).id,
  ];

  testWidgets('a new spend: Tab from the top stops on every control, in '
      'order, then Add', (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final app = TestApp(
      photos: MemoryReceiptPhotos(),
      receiptPicker: FakeReceiptPicker(),
    );
    await tester.runAsync(app.openJournal);
    await app.pump(tester);
    await tester.pumpAndSettle();
    await tester.tapId('home-add');
    await tester.pumpAndSettle();

    final cats = tiles();
    expect(cats, isNotEmpty, reason: 'the category tiles');
    expect(cats, contains('add-cat-food'));
    final expected = [
      'add-back',
      'add-seg-spent',
      'add-seg-saved',
      'add-amount',
      'add-currency',
      ...cats,
      'add-note',
      'add-feel-worth',
      'add-feel-not-sure',
      'add-feel-not-really',
      'add-date',
      'add-photo',
      'add-repeat',
      'add-submit',
    ];
    for (final id in expected) {
      expect(byId(id), findsOneWidget, reason: '$id is in the sheet');
    }

    // From the top: the close button, by a key.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    tester.focusOfId('add-back').requestFocus();
    await tester.pumpAndSettle();
    expect(focusedId(), 'add-back');
    final stops = <String>['add-back'];
    for (var i = 0; i < expected.length + 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      // A stop with no id is listed as such (and fails the list), so a
      // failure shows where it was.
      final id =
          focusedId() ?? '(no id: ${FocusManager.instance.primaryFocus})';
      stops.add(id);
      if (id == 'add-submit') break;
    }
    expect(stops, expected);
  });
}
