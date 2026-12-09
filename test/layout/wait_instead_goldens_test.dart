// Goldens at 320 dp ×2, light and dark, in English and German: the Add
// sheet at its end, "Wait a day instead" after Repeat (WI1, WI2), and
// Home right after it, "On your wait list" with Undo (WI3, WI4).
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/features/add/entry_sheet.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

/// In every layout case: a new spend typed (an amount, a category, a note),
/// "Wait a day instead" ready as the form's last row; then tapped, Home
/// with the message and Undo.
void main() {
  setUpAll(loadAppFonts);

  Finder sheetList() => find
      .descendant(of: find.byType(EntrySheet), matching: find.byType(Scrollable))
      .first;

  Future<void> sheetTap(WidgetTester tester, String id) async {
    await tester.scrollUntilVisible(byId(id), 120, scrollable: sheetList());
    await tester.pumpAndSettle();
    await tester.tap(byId(id));
    await tester.pumpAndSettle();
  }

  /// The Add sheet over Home, a spend typed; [german]: a phone in German.
  Future<void> open(WidgetTester tester, LayoutCase c, {bool german = false}) async {
    setLayout(tester, c);
    final app = german
        ? TestApp(
            shippedLocales: AppConfig.shippedLanguages,
            deviceLanguage: 'de',
            deviceCountry: 'DE',
            deviceLocaleName: 'de_DE',
            currency: 'EUR',
          )
        : TestApp(currency: 'USD');
    app.prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    await app.pump(tester);
    await tester.pumpAndSettle();
    await tester.tapId('home-add');
    await tester.pumpAndSettle();
    await tester.enterId('add-amount', '129');
    await sheetTap(tester, 'add-cat-shopping');
    // Lower in the sheet: built once scrolled to (German at text ×2).
    await tester.scrollUntilVisible(byId('add-note'), 120, scrollable: sheetList());
    await tester.pumpAndSettle();
    await tester.enterId('add-note', german ? 'Kopfhörer' : 'Headphones');
    // At its end: the form's last rows, Repeat and Wait a day instead.
    await settleForGolden(tester, sheetList(), end: true);
    expect(byId('add-repeat'), findsOneWidget);
    expect(byId('add-wait-instead'), findsOneWidget);
  }

  for (final c in layoutCases) {
    for (final german in [false, true]) {
      final lang = german ? 'German' : 'English';
      final suffix = german ? '-de' : '';
      testWidgets(
        '${german ? 'WI2' : 'WI1'} the Add sheet: Wait a day instead at the end of '
        'the form, in $lang ($c)',
        (tester) async {
          await open(tester, c, german: german);
          await expectSoundLayout(tester, reason: 'WI sheet');
          expect(
            tester.getRect(byId('add-wait-instead')).top,
            greaterThanOrEqualTo(tester.getRect(byId('add-repeat')).bottom),
          );
          expect(
            tester.getRect(byId('add-wait-instead')).bottom,
            lessThanOrEqualTo(tester.getRect(byId('add-submit')).top),
          );
          if (c.takesGolden) {
            await expectLayoutGolden(
              tester,
              c,
              screen: 'add-sheet',
              state: 'wait-instead$suffix',
              stateId: german ? 'WI2' : 'WI1',
            );
          }
        },
      );

      testWidgets(
        '${german ? 'WI4' : 'WI3'} Home after Wait a day instead: the '
        'message with Undo, in $lang ($c)',
        (tester) async {
          await open(tester, c, german: german);
          await tester.tapId('add-wait-instead');
          expect(byId('home-screen'), findsOneWidget);
          expect(byId('add-wait-undo'), findsOneWidget);
          await expectSoundLayout(tester, reason: 'WI snack');
          if (c.takesGolden) {
            await expectLayoutGolden(
              tester,
              c,
              screen: 'home',
              state: 'wait-snack$suffix',
              stateId: german ? 'WI4' : 'WI3',
            );
          }
        },
      );
    }
  }
}
