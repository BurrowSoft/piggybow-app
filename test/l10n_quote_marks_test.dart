import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Quotation marks in what people read are each language's own, never a
/// typewriter's straight " and never another language's: English, Spanish
/// and Portuguese “…”; French « … » with a no-break space inside; German
/// „…“.
void main() {
  Map<String, String> strings(String locale) {
    final arb =
        jsonDecode(File('lib/l10n/app_$locale.arb').readAsStringSync())
            as Map<String, Object?>;
    return {
      for (final e in arb.entries)
        if (!e.key.startsWith('@') && e.value is String)
          e.key: e.value! as String,
    };
  }

  List<String> keysWhere(String locale, bool Function(String) bad) => [
    for (final e in strings(locale).entries)
      if (bad(e.value)) e.key,
  ];

  for (final locale in ['en', 'de', 'es', 'fr', 'pt']) {
    test('$locale: no straight double quote', () {
      expect(strings(locale), isNotEmpty);
      expect(keysWhere(locale, (v) => v.contains('"')), isEmpty);
    });
  }

  for (final locale in ['en', 'es', 'pt']) {
    test('$locale: “…”, never « », never German „', () {
      expect(strings(locale), isNotEmpty);
      expect(keysWhere(locale, (v) => v.contains('«') || v.contains('»')), isEmpty);
      expect(keysWhere(locale, (v) => v.contains('„')), isEmpty);
    });
  }

  test('de: „…“, never « », never English ”', () {
    expect(strings('de'), isNotEmpty);
    expect(keysWhere('de', (v) => v.contains('«') || v.contains('»')), isEmpty);
    // German closes with “ (U+201C): the English closing ” (U+201D)
    // is a mixed style.
    expect(keysWhere('de', (v) => v.contains('”')), isEmpty);
  });

  test('fr: « … » with a no-break space inside', () {
    expect(strings('fr'), isNotEmpty);
    // A no-break space, or the narrow one.
    const space = {'\u00A0', '\u202F'};
    bool cramped(String v) {
      for (var i = 0; i < v.length; i++) {
        if (v[i] == '«' && (i + 1 >= v.length || !space.contains(v[i + 1]))) {
          return true;
        }
        if (v[i] == '»' && (i == 0 || !space.contains(v[i - 1]))) return true;
      }
      return false;
    }

    expect(keysWhere('fr', cramped), isEmpty);
    // The control: a guillemet with an ordinary space is caught.
    expect(cramped('« Répéter »'), isTrue);
    expect(cramped('«\u00A0Répéter\u00A0»'), isFalse);
  });
}
