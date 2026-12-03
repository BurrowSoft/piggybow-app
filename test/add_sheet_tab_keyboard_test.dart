import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/semantics_id.dart';

import 'helpers.dart';
import 'helpers/receipt_fakes.dart';

/// F-166-1: from the note, Tab reaches every control below it in the Add
/// sheet, in order, with the phone's keyboard up as with it down. The
/// sheet's form was a lazily built list: with the keyboard up, the controls
/// out of view weren't built yet, so Tab never stopped on them.
void main() {
  /// Below the note, for a new spend on a phone with a receipt picker: the
  /// feelings, the day, the photo, Repeat, then Add in the bar under the form.
  const belowNote = [
    'add-feel-worth',
    'add-feel-not-sure',
    'add-feel-not-really',
    'add-date',
    'add-photo',
    'add-repeat',
    'add-submit',
  ];

  /// The id of the control that has the keyboard focus, if any.
  String? focusedId() {
    final at = FocusManager.instance.primaryFocus?.context;
    String? id;
    at?.visitAncestorElements((e) {
      final w = e.widget;
      if (w is TestId) id = w.id;
      return id == null;
    });
    return id;
  }

  /// The Add sheet on a 360 dp wide phone [height] dp high, its text at
  /// [textScale], the phone's keyboard [keyboard] dp high, the focus on the
  /// note; then Tab, up to Add: where it stopped.
  Future<List<String>> tabFromNote(
    WidgetTester tester, {
    required double height,
    required double keyboard,
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = Size(360 * 3, height * 3);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = TestApp(
      photos: MemoryReceiptPhotos(),
      receiptPicker: FakeReceiptPicker(),
    );
    await tester.runAsync(app.openJournal);
    await app.pump(tester);
    await tester.pumpAndSettle();
    await tester.tapId('home-add');
    await tester.pumpAndSettle();
    // As on the phone: the note reached and focused, then its keyboard up.
    await tester.revealId('add-note');
    expect(byId('add-note'), findsOneWidget);
    tester.focusOfId('add-note').requestFocus();
    await tester.pumpAndSettle();
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 3);
    await tester.pumpAndSettle();
    expect(focusedId(), 'add-note');
    final stops = <String>[];
    for (var i = 0; i < belowNote.length + 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final id = focusedId();
      if (id == null) break;
      stops.add(id);
      if (id == 'add-submit') break;
    }
    return stops;
  }

  testWidgets('a tall phone, the keyboard down: Tab from the note stops on '
      'each control below it, in order', (tester) async {
    expect(await tabFromNote(tester, height: 1600, keyboard: 0), belowNote);
  });

  testWidgets('a 640 dp phone, the keyboard up (300 dp): the same stops, '
      'none skipped', (tester) async {
    expect(await tabFromNote(tester, height: 640, keyboard: 300), belowNote);
  });

  testWidgets('the hardest case: a 640 dp phone, text x2, the keyboard up '
      '(300 dp): the same stops, the form at its longest', (tester) async {
    expect(
      await tabFromNote(tester, height: 640, keyboard: 300, textScale: 2),
      belowNote,
    );
  });
}
