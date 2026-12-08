import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/features/pig/pig_view.dart';
import 'package:piggybow/pig/pig_mood.dart';
import 'package:piggybow/pig/pig_outfit.dart';

/// The pig's outfits (feature 46, Plus): six, one at a time, each a layer
/// over whichever face shows. The Santa hat is offered and worn only from
/// 1 December to 6 January. Nothing's worn without Plus on.
void main() {
  test('six outfits, each with its stored id and its own layer', () {
    expect([for (final o in PigOutfit.values) o.id], [
      'scarf',
      'beanie',
      'bow',
      'sunglasses',
      'party_hat',
      'santa_hat',
    ]);
    for (final o in PigOutfit.values) {
      expect(PigOutfit.fromId(o.id), o);
      expect(o.asset, 'assets/pig/outfits/${o.id}.svg');
    }
    expect(PigOutfit.fromId('cape'), isNull);
    expect(PigOutfit.fromId(null), isNull);
  });

  test("the Santa hat's season: 1 December to 6 January, in any year", () {
    for (final (day, inSeason) in [
      (DateTime(2026, 11, 30), false),
      (DateTime(2026, 12, 1), true),
      (DateTime(2026, 12, 31), true),
      (DateTime(2027, 1, 6), true),
      (DateTime(2027, 1, 7), false),
      (DateTime(2027, 7, 15), false),
    ]) {
      expect(santaSeason(day), inSeason, reason: '$day');
    }
  });

  test('what the picker offers: the Santa hat only in its season', () {
    expect(
      offeredOutfits(DateTime(2026, 10, 2)),
      isNot(contains(PigOutfit.santaHat)),
    );
    expect(offeredOutfits(DateTime(2026, 10, 2)), hasLength(5));
    expect(offeredOutfits(DateTime(2026, 12, 10)), PigOutfit.values);
  });

  test('what the pig wears: the choice, with Plus on, the Santa hat in its '
      'season; nothing otherwise', () {
    final october = DateTime(2026, 10, 2);
    final december = DateTime(2026, 12, 10);
    expect(wornOutfit(PigOutfit.scarf, plusActive: true, today: october),
        PigOutfit.scarf);
    expect(wornOutfit(PigOutfit.scarf, plusActive: false, today: october),
        isNull);
    expect(wornOutfit(null, plusActive: true, today: october), isNull);
    expect(wornOutfit(PigOutfit.santaHat, plusActive: true, today: december),
        PigOutfit.santaHat);
    expect(wornOutfit(PigOutfit.santaHat, plusActive: true, today: october),
        isNull);
  });

  testWidgets('a PigView wears the outfit of the scope it sits in; a plain '
      'one (onboarding) and one with no scope wear none', (tester) async {
    Finder layer(PigOutfit o) => find.byKey(ValueKey('pig-outfit-${o.id}'));
    await tester.pumpWidget(
      const MaterialApp(
        home: PigOutfitScope(
          outfit: PigOutfit.scarf,
          child: Column(
            children: [
              PigView(mood: PigMood.happy, size: 80),
              PigView(mood: PigMood.happy, size: 80, plain: true),
            ],
          ),
        ),
      ),
    );
    expect(layer(PigOutfit.scarf), findsOneWidget, reason: 'the first only');
    await tester.pumpWidget(
      const MaterialApp(home: PigView(mood: PigMood.calm, size: 80)),
    );
    expect(layer(PigOutfit.scarf), findsNothing);
    // An outfit given outright (the goldens' grid), over any face.
    for (final mood in PigMood.values) {
      await tester.pumpWidget(
        MaterialApp(
          home: PigView(mood: mood, size: 80, outfit: PigOutfit.sunglasses),
        ),
      );
      expect(layer(PigOutfit.sunglasses), findsOneWidget, reason: '$mood');
    }
  });
}
