// Layout: the receipt photo rows (feature 43) never cut a label, in English
// and German, at 320 and 360 dp, text ×1 and ×2: no text past its lines, and
// no one-line text wider than its box (faded, ellipsized or clipped).

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/features/add/entry_sheet.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import '../helpers/receipt_fakes.dart';
import 'layout_matrix.dart';

/// Every text under [within] shown whole: none past its maxLines, and none
/// that can't wrap (softWrap false, or one line at most) wider than its box.
void expectNothingCut(WidgetTester tester, Finder within, {required String reason}) {
  final paragraphs = [
    for (final e in find.descendant(of: within, matching: find.byType(RichText)).evaluate())
      e.renderObject! as RenderParagraph,
  ];
  expect(paragraphs, isNotEmpty, reason: '$reason: no text found');
  for (final p in paragraphs) {
    final text = p.text.toPlainText();
    expect(p.didExceedMaxLines, isFalse, reason: '$reason: "$text" runs past its lines');
    if (!p.softWrap || p.maxLines == 1) {
      expect(
        p.getMaxIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(p.size.width + 0.5),
        reason: '$reason: "$text" is wider than its box (cut off)',
      );
    }
  }
}

void main() {
  setUpAll(loadAppFonts);
  final picture = receiptPicture();

  // A check that would let a cut label through isn't one: a one-line label
  // too long for its box, faded, is caught.
  testWidgets('the check itself catches a label cut off with a fade', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 120,
            child: Text('A label far too long for this box', key: Key('cut'), maxLines: 1, softWrap: false, overflow: TextOverflow.fade),
          ),
        ),
      ),
    );
    expect(() => expectNothingCut(tester, find.byKey(const Key('cut')), reason: 'cut'), throwsA(isA<TestFailure>()));
  });

  Finder sheetList() => find.descendant(of: find.byType(EntrySheet), matching: find.byType(Scrollable)).first;

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  for (final c in layoutCases.where((c) => c.brightness == Brightness.light)) {
    for (final german in [false, true]) {
      final lang = german ? 'de' : 'en';
      testWidgets('the receipt photo rows, nothing cut ($lang, $c)', (tester) async {
        setLayout(tester, c);
        final app = german
            ? TestApp(
                shippedLocales: AppConfig.shippedLanguages,
                deviceLanguage: 'de',
                deviceCountry: 'DE',
                deviceLocaleName: 'de_DE',
                currency: 'EUR',
                photos: MemoryReceiptPhotos(),
                receiptPicker: FakeReceiptPicker(),
              )
            : TestApp(currency: 'USD', photos: MemoryReceiptPhotos(), receiptPicker: FakeReceiptPicker());
        await tester.runAsync(app.openJournal);
        await tester.runAsync(() async {
          final lunch = await app.journal.addEntry(
            type: EntryType.spent,
            amountMinor: 1250,
            currency: german ? 'EUR' : 'USD',
            localDate: '2026-10-01',
            category: SpendCategory.food,
          );
          await app.journal.updateEntry(lunch.copyWith(photo: await app.journal.savePhoto(picture)));
        });
        await app.pump(tester, location: '/timeline');
        await settle(tester, byId('tl-add'));

        // Adding: "Add a receipt photo".
        await tester.tapId('tl-add');
        await settle(tester, byId('add-amount'));
        await tester.scrollUntilVisible(byId('add-photo'), 120, scrollable: sheetList());
        await tester.pumpAndSettle();
        expectNothingCut(tester, byId('add-photo'), reason: 'add-photo');
        await tester.tapId('add-back');
        await tester.pumpAndSettle();

        // Editing one with a photo: Replace and Remove.
        await tester.tapId('tl-row-entry-1');
        await settle(tester, byId('photo-thumb'));
        for (final id in ['photo-replace', 'photo-remove']) {
          await tester.scrollUntilVisible(byId(id), 120, scrollable: sheetList());
          await tester.pumpAndSettle();
          expectNothingCut(tester, byId(id), reason: id);
        }
      });
    }
  }
}
