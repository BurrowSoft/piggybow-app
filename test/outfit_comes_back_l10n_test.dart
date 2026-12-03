import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/features/me/outfit_picker.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/pig/pig_outfit.dart';

/// Me → Outfit's subtitle while Plus is off with an outfit chosen, for every
/// outfit in every language: the verb agrees with the outfit's name
/// (sunglasses are plural in English, Spanish, French and Portuguese). A new
/// outfit fails here until its line is written out, and so checked, in each.
void main() {
  const expected = <String, Map<PigOutfit, String>>{
    'en': {
      PigOutfit.scarf: 'None for now · Scarf comes back with Plus',
      PigOutfit.beanie: 'None for now · Beanie comes back with Plus',
      PigOutfit.bow: 'None for now · Bow comes back with Plus',
      PigOutfit.sunglasses: 'None for now · Sunglasses come back with Plus',
      PigOutfit.partyHat: 'None for now · Party hat comes back with Plus',
      PigOutfit.santaHat: 'None for now · Santa hat comes back with Plus',
    },
    'de': {
      PigOutfit.scarf: 'Vorerst keins · Schal kommt mit Plus zurück',
      PigOutfit.beanie: 'Vorerst keins · Mütze kommt mit Plus zurück',
      PigOutfit.bow: 'Vorerst keins · Schleife kommt mit Plus zurück',
      PigOutfit.sunglasses:
          'Vorerst keins · Sonnenbrille kommt mit Plus zurück',
      PigOutfit.partyHat: 'Vorerst keins · Partyhut kommt mit Plus zurück',
      PigOutfit.santaHat:
          'Vorerst keins · Weihnachtsmütze kommt mit Plus zurück',
    },
    'es': {
      PigOutfit.scarf: 'Ninguno por ahora · Bufanda vuelve con Plus',
      PigOutfit.beanie: 'Ninguno por ahora · Gorro vuelve con Plus',
      PigOutfit.bow: 'Ninguno por ahora · Lazo vuelve con Plus',
      PigOutfit.sunglasses:
          'Ninguno por ahora · Lentes de sol vuelven con Plus',
      PigOutfit.partyHat: 'Ninguno por ahora · Gorro de fiesta vuelve con Plus',
      PigOutfit.santaHat:
          'Ninguno por ahora · Gorro de Papá Noel vuelve con Plus',
    },
    'fr': {
      PigOutfit.scarf: "Aucune pour l'instant · Écharpe revient avec Plus",
      PigOutfit.beanie: "Aucune pour l'instant · Bonnet revient avec Plus",
      PigOutfit.bow: "Aucune pour l'instant · Nœud revient avec Plus",
      PigOutfit.sunglasses:
          "Aucune pour l'instant · Lunettes de soleil reviennent avec Plus",
      PigOutfit.partyHat:
          "Aucune pour l'instant · Chapeau de fête revient avec Plus",
      PigOutfit.santaHat:
          "Aucune pour l'instant · Bonnet de Père Noël revient avec Plus",
    },
    'pt': {
      PigOutfit.scarf: 'Nenhum por enquanto · Cachecol volta com o Plus',
      PigOutfit.beanie: 'Nenhum por enquanto · Gorro volta com o Plus',
      PigOutfit.bow: 'Nenhum por enquanto · Laço volta com o Plus',
      PigOutfit.sunglasses:
          'Nenhum por enquanto · Óculos de sol voltam com o Plus',
      PigOutfit.partyHat:
          'Nenhum por enquanto · Chapéu de festa volta com o Plus',
      PigOutfit.santaHat:
          'Nenhum por enquanto · Gorro de Papai Noel volta com o Plus',
    },
  };

  // In the Santa hat's season, so every outfit is offered.
  final today = DateTime(2026, 12, 10);

  for (final MapEntry(key: lang, value: lines) in expected.entries) {
    test('$lang: every outfit, its verb agreeing with its name', () {
      final l10n = lookupAppLocalizations(Locale(lang));
      expect(lines.keys.toSet(), PigOutfit.values.toSet(), reason: lang);
      for (final outfit in PigOutfit.values) {
        expect(
          outfitRowSubtitle(
            l10n,
            chosen: outfit,
            plusActive: false,
            today: today,
          ),
          lines[outfit],
          reason: '$lang ${outfit.id}',
        );
      }
    });
  }
}
