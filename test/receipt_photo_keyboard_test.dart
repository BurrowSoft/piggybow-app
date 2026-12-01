import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';
import 'helpers/receipt_fakes.dart';

/// The receipt photo's choices (Take a photo, Choose a photo, Cancel) never
/// open behind the keyboard: a tap on "Add a receipt photo" right after
/// typing the amount closes the keyboard first, and the choices stand above
/// whatever room the keyboard still takes while it goes.
void main() {
  /// Text fields that have the focus (and so the keyboard).
  List<EditableText> focusedFields(WidgetTester tester) => [
    for (final e in tester.widgetList<EditableText>(find.byType(EditableText)))
      if (e.focusNode.hasFocus) e,
  ];

  testWidgets('the amount typed, then Add a receipt photo: no field keeps the focus, '
      'and the three choices show above the keyboard', (tester) async {
    const height = 780.0;
    // The phone's keyboard while the amount has the focus.
    const keyboard = 300.0;
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, height * 3);
    addTearDown(tester.view.reset);
    final app = TestApp(photos: MemoryReceiptPhotos(), receiptPicker: FakeReceiptPicker());
    await tester.runAsync(app.openJournal);
    await app.pump(tester);
    await tester.tapId('tab-timeline');
    await tester.pumpAndSettle();
    // An empty Timeline: its own Add opens the sheet.
    await tester.tapId('tl-empty-add');
    await tester.enterId('add-amount', '12');
    tester.view.viewInsets = const FakeViewPadding(bottom: keyboard * 3);
    await tester.pumpAndSettle();
    expect(focusedFields(tester), isNotEmpty, reason: 'the amount has the focus');

    await tester.revealId('add-photo');
    await tester.tapId('add-photo');
    await tester.pumpAndSettle();

    expect(focusedFields(tester), isEmpty, reason: 'the keyboard closes first');
    // A keyboard can take its time to go: the choices stand above it.
    for (final id in ['photo-take', 'photo-choose', 'photo-cancel']) {
      final r = tester.getRect(byId(id));
      expect(r.top, greaterThanOrEqualTo(0), reason: id);
      expect(r.bottom, lessThanOrEqualTo(height - keyboard), reason: '$id above the keyboard');
    }
  });
}
