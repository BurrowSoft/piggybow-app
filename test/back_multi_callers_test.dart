import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// F-BACK-MULTI: a category's page and the currency picker have more than
/// one way in, and each caller says where back goes (or keeps the plain
/// back). A new way in has to be decided, not left to the default by
/// accident: this list is every place in lib/ that opens either page.
void main() {
  test('every way into a category or the currency picker is a known one', () {
    final opens = RegExp(
      r'CategoryRoutes\.(create|edit)\b|changeCurrency\(|CurrencyPickerScreen\(',
    );
    final found = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll(r'\', '/');
      for (final line in f.readAsLinesSync()) {
        for (final m in opens.allMatches(line)) {
          found.add('$path ${m[0]}');
        }
      }
    }
    found.sort();
    expect(found, [
      // The Add sheet: the plain back (UX's call, F-BACK-MULTI).
      'lib/features/add/entry_sheet.dart CategoryRoutes.create',
      'lib/features/add/entry_sheet.dart CurrencyPickerScreen(',
      // Categories: "Back to Categories", through _open's extra.
      'lib/features/categories/categories_screen.dart CategoryRoutes.create',
      'lib/features/categories/categories_screen.dart CategoryRoutes.edit',
      // The picker itself: its definition, and changeCurrency's push.
      'lib/features/currency/currency_picker.dart CurrencyPickerScreen(',
      'lib/features/currency/currency_picker.dart CurrencyPickerScreen(',
      'lib/features/currency/currency_picker.dart changeCurrency(',
      // Me: "Back to Me".
      'lib/features/me/me_screen.dart changeCurrency(',
      // Onboarding: the plain back.
      'lib/features/onboarding/onboarding_screens.dart changeCurrency(',
      // The route itself.
      'lib/router.dart CategoryRoutes.create',
    ]);
  });
}
