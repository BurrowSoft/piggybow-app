// Goldens: receipt photos (feature 43) at 320 dp ×2, light and dark, in
// English and German: the Add sheet's "Add a receipt photo" row (RC1); the
// edit sheet with a photo, its thumbnail, Replace and Remove (RC2); the
// photo full screen (RC3); and a Timeline row's receipt mark (RC4).
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/features/add/entry_sheet.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import '../helpers/receipt_fakes.dart';
import 'layout_matrix.dart';

void main() {
  setUpAll(loadAppFonts);
  final picture = receiptPicture();

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Finder sheetList() => find.descendant(of: find.byType(EntrySheet), matching: find.byType(Scrollable)).first;

  /// The app on Timeline with one lunch (with a photo when [photo]) and one
  /// coffee without.
  Future<TestApp> open(WidgetTester tester, LayoutCase c, {required bool german, bool photo = true}) async {
    setLayout(tester, c);
    final app =
        (german
              ? TestApp(
                  shippedLocales: AppConfig.shippedLanguages,
                  deviceLanguage: 'de',
                  deviceCountry: 'DE',
                  deviceLocaleName: 'de_DE',
                  currency: 'EUR',
                  photos: MemoryReceiptPhotos(),
                  receiptPicker: FakeReceiptPicker(),
                )
              : TestApp(currency: 'USD', photos: MemoryReceiptPhotos(), receiptPicker: FakeReceiptPicker()))
          ..prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() async {
      final currency = german ? 'EUR' : 'USD';
      final lunch = await app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 1250,
        currency: currency,
        localDate: '2026-10-01',
        category: SpendCategory.food,
        note: german ? 'Mittagessen' : 'Lunch',
      );
      if (photo) await app.journal.updateEntry(lunch.copyWith(photo: await app.journal.savePhoto(picture)));
      await app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 350,
        currency: currency,
        localDate: '2026-10-01',
        category: SpendCategory.food,
        note: german ? 'Kaffee' : 'Coffee',
      );
    });
    await app.pump(tester, location: '/timeline');
    await settle(tester, byId('tl-row-entry-1'));
    return app;
  }

  /// The photo decoded before the shot, so it's drawn, not blank.
  Future<void> decodePhotos(WidgetTester tester) async {
    for (final element in find.byType(Image).evaluate()) {
      final image = element.widget as Image;
      await tester.runAsync(() => precacheImage(image.image, element));
    }
    await tester.pumpAndSettle();
  }

  for (final c in layoutCases.where((c) => c.takesGolden)) {
    for (final german in [false, true]) {
      final lang = german ? ' in German' : '';
      final suffix = german ? '-de' : '';

      testWidgets('RC1 the Add sheet\'s receipt photo row$lang ($c)', (tester) async {
        await open(tester, c, german: german, photo: false);
        await tester.tapId('tl-add');
        await settle(tester, byId('add-amount'));
        await tester.scrollUntilVisible(byId('add-photo'), 120, scrollable: sheetList());
        await tester.pumpAndSettle();
        expect(find.text(german ? 'Belegfoto hinzufügen' : 'Add a receipt photo'), findsOneWidget);
        await expectLayoutGolden(tester, c, screen: 'add-sheet', state: 'receipt-photo-row$suffix', stateId: 'RC1');
      });

      testWidgets('RC2 the edit sheet with a receipt photo$lang ($c)', (tester) async {
        await open(tester, c, german: german);
        await tester.tapId('tl-row-entry-1');
        await settle(tester, byId('photo-thumb'));
        await tester.scrollUntilVisible(byId('photo-remove'), 120, scrollable: sheetList());
        await decodePhotos(tester);
        expect(find.text(german ? 'Foto entfernen' : 'Remove photo'), findsOneWidget);
        await expectLayoutGolden(tester, c, screen: 'add-sheet', state: 'receipt-photo$suffix', stateId: 'RC2');
      });

      testWidgets('RC3 the receipt photo full screen$lang ($c)', (tester) async {
        await open(tester, c, german: german);
        await tester.tapId('tl-row-entry-1');
        await settle(tester, byId('photo-thumb'));
        await tester.scrollUntilVisible(byId('photo-thumb'), 120, scrollable: sheetList());
        await tester.tapId('photo-thumb');
        await settle(tester, byId('receipt-viewer'));
        await decodePhotos(tester);
        await expectLayoutGolden(tester, c, screen: 'receipt-viewer', state: 'open$suffix', stateId: 'RC3');
      });

      testWidgets('RC4 a Timeline row\'s receipt mark$lang ($c)', (tester) async {
        await open(tester, c, german: german);
        final mark = find.descendant(of: byId('tl-row-entry-1'), matching: find.byIcon(Icons.receipt_long_outlined));
        expect(tester.widget<Icon>(mark).semanticLabel, german ? 'Hat ein Belegfoto' : 'Has a receipt photo');
        await expectLayoutGolden(tester, c, screen: 'timeline', state: 'receipt-mark$suffix', stateId: 'RC4');
      });
    }
  }
}
