import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/features/pig/pig_view.dart';
import 'package:piggybow/features/plus/fake_plus_store.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';
import 'package:piggybow/features/plus/plus_store.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/pig/pig_outfit.dart';

import 'helpers.dart';

/// The pig's outfits' screens (feature 46, Plus): Me → Your pig → Outfit and
/// its sheet (None and the outfits on offer, the paywall without Plus on),
/// the outfit worn by Home's pig, gone while Plus is off and back with it,
/// and the Santa hat, offered and worn only from 1 December to 6 January,
/// that quietly goes back to None when its season ends.
void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  const owned = PlusProof(token: 't1', productId: plusPlayProductId);

  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Piggybow',
      packageName: 'com.burrowsoft.piggybow',
      version: '0.1.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Finder textIn(String id, String text) =>
      find.descendant(of: byId(id), matching: find.text(text));

  Finder layer(PigOutfit o) => find.byKey(ValueKey('pig-outfit-${o.id}'));

  Finder anyLayer() => find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('pig-outfit-'),
  );

  Future<({TestApp app, FakePlusStore store, PlusEntitlement? plus})> open(
    WidgetTester tester, {
    String location = '/me',
    bool plusBuild = true,
    bool plusOn = true,
    Clock? clock,
    String? outfit,
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final store = FakePlusStore()..owns = plusOn ? const [owned] : const [];
    final c = clock ?? testClock;
    final plus = plusBuild
        ? PlusEntitlement(store: store, hint: MemoryPlusHint(), clock: c)
        : null;
    final app = TestApp(
      config: AppConfig(flavor: Flavor.staging, plusEnabled: plusBuild),
      plus: plus,
      clock: c,
    );
    if (outfit != null) await app.prefs.setOutfit(outfit);
    await tester.runAsync(app.openJournal);
    await app.pump(tester, location: location);
    await tester.pumpAndSettle();
    return (app: app, store: store, plus: plus);
  }

  Future<void> openSheet(WidgetTester tester) async {
    await settle(tester, byId('me-happy'));
    await tester.revealId('me-outfit');
    await tester.tapId('me-outfit');
    await settle(tester, byId('outfit-sheet'));
  }

  testWidgets('Me → Your pig → Outfit: None to start; the sheet offers None '
      'and five outfits in October; one tap puts the scarf on, and Home\'s '
      'pig wears it', (tester) async {
    final o = await open(tester);
    await settle(tester, byId('me-happy'));
    await tester.revealId('me-outfit');
    expect(textIn('me-outfit', en.meOutfit), findsOneWidget);
    expect(textIn('me-outfit', en.outfitNone), findsOneWidget);
    await openSheet(tester);
    expect(textIn('outfit-sheet', en.outfitSheetTitle), findsOneWidget);
    for (final id in [
      'none',
      'scarf',
      'beanie',
      'bow',
      'sunglasses',
      'party_hat',
    ]) {
      expect(byId('outfit-$id'), findsOneWidget, reason: id);
    }
    expect(byId('outfit-santa_hat'), findsNothing, reason: 'not in October');
    expect(
      tester.getSemantics(byId('outfit-none')),
      isSemantics(isSelected: true),
    );
    await tester.tapId('outfit-scarf');
    await tester.pumpAndSettle();
    expect(byId('outfit-sheet'), findsNothing, reason: 'picked, closed');
    expect(o.app.session.chosenOutfit, PigOutfit.scarf);
    expect(textIn('me-outfit', en.outfitScarf), findsOneWidget);

    await tester.tapId('tab-home');
    await settle(tester, byId('home-week'));
    expect(layer(PigOutfit.scarf), findsOneWidget, reason: "Home's pig");
  });

  testWidgets('the sheet ends with one quiet line: more outfits come with '
      'updates; below every tile, and not a button (F-OUTFIT-MORE)', (
    tester,
  ) async {
    await open(tester);
    await openSheet(tester);
    expect(en.outfitMore, 'More outfits arrive with app updates.');
    // Our own pig after it, decorative: the line reads as the sentence,
    // whole (not split where the last word joins the pig).
    expect(
      find.descendant(of: byId('outfit-more'), matching: find.byType(PigView)),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(en.outfitMore), findsOneWidget);
    expect(find.bySemanticsLabel('updates.'), findsNothing);
    final line = tester.getRect(byId('outfit-more'));
    for (final id in [
      'none',
      'scarf',
      'beanie',
      'bow',
      'sunglasses',
      'party_hat',
    ]) {
      final tile = tester.getRect(byId('outfit-$id'));
      expect(line.top, greaterThanOrEqualTo(tile.bottom), reason: id);
    }
    expect(
      tester.getSemantics(byId('outfit-more')),
      isNot(isSemantics(isButton: true)),
    );
    // Tapping it does nothing: the sheet stays, the pig wears what it did.
    await tester.tapId('outfit-more');
    await tester.pumpAndSettle();
    expect(byId('outfit-sheet'), findsOneWidget);
  });

  testWidgets('every width 320–480 dp at text ×1, ×1.5 and ×2: the pig '
      'stays after the last word, on its line, never alone', (tester) async {
    // A sweep, not one size: the test font's glyphs aren't the app's, so
    // where the line breaks differs; across these widths a pig that could
    // part from its word does, whatever the glyphs.
    await open(tester);
    await openSheet(tester);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    var wrapped = 0;
    for (final scale in [1.0, 1.5, 2.0]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      for (var width = 320; width <= 480; width += 4) {
        // After open(), which sets a 360 dp phone.
        tester.view.devicePixelRatio = 3;
        tester.view.physicalSize = Size(width * 3.0, 1600 * 3.0);
        await tester.pumpAndSettle();
        final at = '$width dp, text ×$scale';
        final para = tester.renderObject<RenderParagraph>(
          find
              .descendant(
                of: byId('outfit-more'),
                matching: find.byType(RichText),
              )
              .first,
        );
        final first = MatrixUtils.transformRect(
          para.getTransformTo(null),
          para
              .getBoxesForSelection(
                const TextSelection(baseOffset: 0, extentOffset: 1),
              )
              .single
              .toRect(),
        );
        final word = tester.getRect(
          find.descendant(
            of: byId('outfit-more'),
            matching: find.text('updates.'),
          ),
        );
        final pig = tester.getRect(
          find.descendant(
            of: byId('outfit-more'),
            matching: find.byType(PigView),
          ),
        );
        if (word.top > first.bottom) wrapped++;
        expect(
          pig.center.dy,
          inInclusiveRange(word.top, word.bottom),
          reason: "$at: on the last word's line",
        );
        expect(
          pig.left,
          greaterThanOrEqualTo(word.right),
          reason: '$at: after the last word',
        );
        expect(
          tester.getRect(byId('outfit-more')).right,
          greaterThanOrEqualTo(pig.right),
          reason: '$at: inside the line',
        );
      }
    }
    expect(wrapped, greaterThan(0), reason: 'the sweep has wrapped lines');
  });

  testWidgets('without Plus on, an outfit opens the paywall; None stays',
      (tester) async {
    final o = await open(tester, plusOn: false);
    await openSheet(tester);
    await tester.tapId('outfit-beanie');
    await settle(tester, byId('plus-screen'));
    tester.expectScreen('plus-screen');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(o.app.session.chosenOutfit, isNull);
  });

  testWidgets('Plus ending: the pig goes plain, the choice is kept and said '
      'to come back; Plus back: the scarf again', (tester) async {
    final o = await open(tester, location: '/', outfit: 'scarf');
    await settle(tester, byId('home-week'));
    expect(layer(PigOutfit.scarf), findsOneWidget);
    o.store.owns = const [];
    await tester.runAsync(o.plus!.refresh);
    await tester.pumpAndSettle();
    expect(anyLayer(), findsNothing);
    expect(o.app.session.chosenOutfit, PigOutfit.scarf, reason: 'kept');
    await tester.tapId('tab-me');
    await settle(tester, byId('me-happy'));
    await tester.revealId('me-outfit');
    expect(
      textIn('me-outfit', en.outfitComesBack(en.outfitScarf, PigOutfit.scarf.id)),
      findsOneWidget,
    );
    expect(
      en.outfitComesBack(en.outfitScarf, PigOutfit.scarf.id),
      'None for now · Scarf comes back with Plus',
    );
    o.store.owns = const [owned];
    await tester.runAsync(o.plus!.refresh);
    await tester.pumpAndSettle();
    await tester.tapId('tab-home');
    await settle(tester, byId('home-week'));
    expect(layer(PigOutfit.scarf), findsOneWidget);
  });

  testWidgets('December: the Santa hat is on offer, and worn', (tester) async {
    final o = await open(
      tester,
      clock: Clock(fixed: DateTime.parse('2026-12-10T08:30:00+07:00')),
    );
    await openSheet(tester);
    expect(byId('outfit-santa_hat'), findsOneWidget);
    await tester.tapId('outfit-santa_hat');
    await tester.pumpAndSettle();
    expect(o.app.session.chosenOutfit, PigOutfit.santaHat);
    expect(textIn('me-outfit', en.outfitSantaHat), findsOneWidget);
  });

  testWidgets('the season ends with the hat on: quietly back to None, no '
      'message', (tester) async {
    final clock = MovableClock(DateTime.parse('2027-01-06T16:00:00Z'));
    final o = await open(
      tester,
      location: '/',
      clock: clock,
      outfit: 'santa_hat',
    );
    await settle(tester, byId('home-week'));
    expect(layer(PigOutfit.santaHat), findsOneWidget, reason: '6 January');
    // 7 January in Bangkok, the app coming back to the front.
    clock.now = DateTime.parse('2027-01-07T02:00:00Z');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(anyLayer(), findsNothing);
    expect(o.app.session.chosenOutfit, isNull, reason: 'back to None');
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('a build without Plus: no Outfit row', (tester) async {
    await open(tester, plusBuild: false, plusOn: false);
    await settle(tester, byId('me-happy'));
    tester.expectScreen('me-screen');
    expect(byId('me-outfit'), findsNothing);
  });
}
