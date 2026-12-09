import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/features/summary/patterns_view.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/summary/patterns.dart';

import '../tool/no_guilt.dart';

/// Decision 97: Piggybow ships in English, German, Portuguese (Brazilian, for
/// every pt phone), Spanish and French. On top of tool/check_l10n.dart's
/// parity (keys, placeholders), each translation keeps CLDR's plural cases,
/// puts French's no-break spaces only where French typography wants them,
/// follows the no-guilt rules in its own words and keeps the names that never
/// change; Android shows the app's own words in each language and lists
/// them for its per-app language setting.
void main() {
  const languages = ['de', 'pt', 'es', 'fr'];
  Map<String, dynamic> arb(String lang) =>
      jsonDecode(File('lib/l10n/app_$lang.arb').readAsStringSync())
          as Map<String, dynamic>;
  Map<String, String> messages(String lang) => {
    for (final e in arb(lang).entries)
      if (!e.key.startsWith('@')) e.key: e.value as String,
  };
  final en = messages('en');
  final nbsp = String.fromCharCode(0x00A0);

  test('the five languages are bundled, each in its own ARB', () {
    expect(
      AppLocalizations.supportedLocales.map((l) => l.languageCode).toSet(),
      containsAll(AppConfig.shippedLanguages),
    );
    for (final lang in languages) {
      expect(arb(lang)['@@locale'], lang);
      expect(messages(lang).keys.toSet(), en.keys.toSet(), reason: lang);
    }
  });

  // CLDR's cardinal categories: German one/other; Portuguese, Spanish and
  // French one/many/other. Exact matches (=0, =1) are always allowed.
  test("every plural uses only its language's cases", () {
    const cases = {
      'de': {'one', 'other'},
      'pt': {'one', 'many', 'other'},
      'es': {'one', 'many', 'other'},
      'fr': {'one', 'many', 'other'},
    };
    final keyword = RegExp(
      r'(?:plural,|\})\s*(zero|one|two|few|many|other)\s*\{',
    );
    for (final lang in languages) {
      for (final MapEntry(:key, :value) in messages(lang).entries) {
        if (!value.contains('plural,')) continue;
        for (final m in keyword.allMatches(value)) {
          expect(cases[lang], contains(m[1]), reason: '$lang $key: ${m[1]}');
        }
        expect(value, contains('other{'), reason: '$lang $key');
      }
    }
  });

  // In Portuguese and French, CLDR's "one" also covers 0. Only
  // sumWorthLine's counts can be 0 (every other plural's is 1 or more where
  // it shows), so there a "one" case needs an =0 case beside it.
  test("a count of 0 never reads as one, in Portuguese and French", () {
    for (final lang in ['pt', 'fr']) {
      for (final key in ['sumWorthLine', 'pinDotsCount', 'pinDotsOf']) {
        final line = messages(lang)[key]!;
        expect(
          '=0{'.allMatches(line).length,
          greaterThanOrEqualTo('one{'.allMatches(line).length),
          reason: '$lang $key',
        );
      }
    }
  });

  test("French's no-break spaces sit before ? ! : ; % and inside « », "
      "German's only inside \"Z. B.\", and no other language has one", () {
    for (final MapEntry(:key, :value) in messages('fr').entries) {
      for (var i = 0; i < value.length; i++) {
        if (value[i] != nbsp) continue;
        final before = i > 0 ? value[i - 1] : '';
        final after = i + 1 < value.length ? value[i + 1] : '';
        expect(
          '?!:;%»→'.contains(after) && after.isNotEmpty || before == '«',
          isTrue,
          reason: 'fr $key: "$value"',
        );
      }
      // A plain space there would let the line break before the sign.
      expect(RegExp(r' [?!:;]').hasMatch(value), isFalse, reason: 'fr $key');
    }
    for (final MapEntry(:key, :value) in messages('de').entries) {
      // The abbreviation kept on one line: "Z." and "B." never split.
      expect(
        value.replaceAll('Z.${nbsp}B.', '').replaceAll('$nbsp→', '').contains(nbsp),
        isFalse,
        reason: 'de $key: "$value"',
      );
      expect(value.contains('Z. B.'), isFalse, reason: 'de $key');
    }
    for (final lang in ['de', 'pt', 'es']) {
      for (final MapEntry(:key, :value) in messages(lang).entries) {
        if (lang != 'de') {
          // Only before "→", so the arrow never starts a line.
          expect(
            value.replaceAll('$nbsp→', '').contains(nbsp),
            isFalse,
            reason: '$lang $key',
          );
        }
        expect(value.contains(String.fromCharCode(0x202F)), isFalse, reason: '$lang $key');
      }
    }
  });

  test("no guilt, in each language's own words", () {
    for (final lang in ['en', ...languages]) {
      expect(
        findGuilt(arb(lang), banned: bannedByLanguage[lang]!),
        isEmpty,
        reason: lang,
      );
    }
    // Every bundled ARB has a list (the tool fails closed without one).
    for (final f in Directory('lib/l10n').listSync()) {
      final lang = arbLanguage(f.path);
      if (lang != null) expect(bannedByLanguage, contains(lang), reason: f.path);
    }
    // Each list catches what it's for…
    for (final (lang, text) in [
      ('de', 'Du hast zu viel ausgegeben.'),
      ('pt', 'Você gastou demais.'),
      ('es', 'Gastaste demasiado.'),
      ('fr', 'Tu as trop dépensé.'),
      ('es', 'No olvides anotarlo.'),
      ('fr', "N'oublie pas ta série !"),
    ]) {
      expect(findGuilt({'a': text}, banned: bannedByLanguage[lang]!), isNotEmpty, reason: text);
    }
    // …and not the words around it.
    for (final (lang, text) in [
      ('de', 'Entschuldigung, versuch es noch mal.'),
      ('es', 'Disculpa, inténtalo de nuevo.'),
      ('fr', 'Mauvais mot de passe.'),
      ('pt', 'Os demais registros ficam como estão.'),
    ]) {
      expect(findGuilt({'a': text}, banned: bannedByLanguage[lang]!), isEmpty, reason: text);
    }
  });

  test('the names that never change stay as they are', () {
    final plus = RegExp(r'\bPlus\b');
    for (final lang in languages) {
      final t = messages(lang);
      for (final MapEntry(:key, :value) in en.entries) {
        for (final name in ['Piggybow', 'Face ID', 'Touch ID', 'Google Play', 'App Store']) {
          if (value.contains(name)) {
            expect(t[key], contains(name), reason: '$lang $key: $name');
          }
        }
        if (plus.hasMatch(value)) {
          expect(plus.hasMatch(t[key]!), isTrue, reason: '$lang $key: Plus');
        }
      }
    }
  });

  test('French pig tips are "astuces"; "conseil" means only financial '
      'advice', () {
    final fr = messages('fr');
    final financial = RegExp(r'conseils? financiers?', caseSensitive: false);
    for (final MapEntry(:key, :value) in fr.entries) {
      final rest = value.replaceAll(financial, '');
      expect(
        rest.toLowerCase().contains('conseil'),
        isFalse,
        reason: 'fr $key: "$value"',
      );
    }
    expect(fr['mePigTips'], 'Astuces du petit cochon');
  });

  test("Android shows the app's own words in each language", () {
    const long = {
      'de': 'Ausgabe hinzufügen',
      'pt': 'Adicionar gasto',
      'es': 'Agregar gasto',
      'fr': 'Ajouter une dépense',
    };
    for (final lang in languages) {
      final res = File(
        'android/app/src/main/res/values-$lang/strings.xml',
      ).readAsStringSync();
      String string(String name) =>
          RegExp('<string name="$name">([^<]*)</string>')
              .firstMatch(res)!
              .group(1)!
              .replaceAll(r"\'", "'")
              .replaceAll(r'\"', '"');
      final t = messages(lang);
      expect(string('shortcut_add_short'), t['addSubmit'], reason: lang);
      expect(string('widget_description'), t['widgetDescription'], reason: lang);
      expect(string('widget_tap_to_open'), t['widgetLocked'], reason: lang);
      expect(string('shortcut_add_long'), long[lang], reason: lang);
    }
  });

  test("Android 13's per-app language list is the shipped languages", () {
    final config = File(
      'android/app/src/main/res/xml/locales_config.xml',
    ).readAsStringSync();
    expect(
      [
        for (final m in RegExp(r'<locale android:name="([^"]+)"/>').allMatches(config))
          m[1],
      ],
      [for (final l in AppConfig.shippedLanguages) l == 'pt' ? 'pt-BR' : l],
    );
    expect(
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
      contains('android:localeConfig="@xml/locales_config"'),
    );
  });

  test('a weekday line starts with a capital, in every language', () async {
    await initializeDateFormatting();
    for (final (lang, dateLocale) in [
      ('en', 'en_US'),
      ('de', 'de_DE'),
      ('pt', 'pt_BR'),
      ('es', 'es_ES'),
      ('fr', 'fr_FR'),
    ]) {
      final l10n = lookupAppLocalizations(Locale(lang));
      for (var day = DateTime.monday; day <= DateTime.sunday; day++) {
        final text = patternText(
          l10n,
          FeelingPattern.weekdayWorth(day),
          dateLocale: dateLocale,
          customs: const {},
        );
        expect(text[0], text[0].toUpperCase(), reason: '$lang: "$text"');
      }
    }
    expect(sentenceStart('sábado: la mayoría'), 'Sábado: la mayoría');
    expect(sentenceStart('Le samedi'), 'Le samedi');
    expect(sentenceStart(''), '');
  });
}
