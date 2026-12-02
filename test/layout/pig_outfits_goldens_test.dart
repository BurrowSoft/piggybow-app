// Goldens: the pig's outfits (feature 46, Plus), for PB UX & PM's look and
// Vitor's: each outfit on each of the four faces as one grid (OF1, light and
// dark), the outfit sheet in Me (OF2) and Home's pig wearing the scarf
// (OF3), the last two in the layout matrix. In 46-A the outfits are
// placeholder shapes that prove the layering; 46-B's art replaces them.
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/features/pig/pig_view.dart';
import 'package:piggybow/features/plus/fake_plus_store.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';
import 'package:piggybow/features/plus/plus_store.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/pig/pig_mood.dart';
import 'package:piggybow/pig/pig_outfit.dart';
import 'package:piggybow/theme/theme.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import '../helpers/goldens.dart';
import 'layout_matrix.dart';

void main() {
  const owned = PlusProof(token: 't1', productId: plusPlayProductId);
  setUpAll(loadAppFonts);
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

  Finder listIn(String id) =>
      find.descendant(of: byId(id), matching: find.byType(Scrollable)).first;

  bool shoots(LayoutCase c) =>
      c.takesGolden || (c.width == 360 && c.textScale == 1);

  // OF1: rows are the faces, columns None and the six outfits.
  for (final brightness in Brightness.values) {
    testWidgets('OF1 each outfit on each face (${brightness.name})', (
      tester,
    ) async {
      const cell = 64.0;
      const columns = 7;
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(
        (columns * cell + 16) * 3,
        (PigMood.values.length * cell + 16) * 3,
      );
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.view.reset);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(brightness, disableAnimations: true),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                children: [
                  for (final mood in PigMood.values)
                    Row(
                      children: [
                        PigView(mood: mood, size: cell, plain: true),
                        for (final o in PigOutfit.values)
                          PigView(mood: mood, size: cell, outfit: o),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectGolden(
        tester,
        find.byType(MaterialApp),
        screen: 'pig-outfits',
        state: 'grid',
        stateId: 'OF1',
        brightness: brightness,
        width: (columns * cell + 16).round(),
        textScale: 1,
      );
    });
  }

  /// Me or Home with Plus on, in December (the Santa hat on offer), tests
  /// running on 10 December 2026 in Bangkok.
  Future<TestApp> open(
    WidgetTester tester,
    LayoutCase c, {
    String location = '/me',
    String? outfit,
  }) async {
    setLayout(tester, c);
    final clock = Clock(fixed: DateTime.parse('2026-12-10T08:30:00+07:00'));
    final app = TestApp(
      config: const AppConfig(flavor: Flavor.staging, plusEnabled: true),
      plus: PlusEntitlement(
        store: FakePlusStore()..owns = const [owned],
        hint: MemoryPlusHint(),
        clock: clock,
      ),
      clock: clock,
    )..prefs.appearance = c.appearance;
    if (outfit != null) await app.prefs.setOutfit(outfit);
    await tester.runAsync(app.openJournal);
    await app.pump(tester, location: location);
    await tester.pumpAndSettle();
    return app;
  }

  for (final c in layoutCases) {
    testWidgets('OF2 the outfit sheet ($c)', (tester) async {
      await open(tester, c, outfit: 'scarf');
      await settle(tester, byId('me-happy'));
      await tester.revealId('me-outfit');
      await tester.tapId('me-outfit');
      await settle(tester, byId('outfit-sheet'));
      await expectSoundLayout(tester, reason: 'OF2 $c');
      if (!shoots(c)) return;
      await expectLayoutGoldens(
        tester,
        c,
        listIn('outfit-sheet'),
        screen: 'pig-outfits',
        state: 'sheet',
        stateId: 'OF2',
      );
    });

    testWidgets("OF3 Home's pig in its scarf ($c)", (tester) async {
      await open(tester, c, location: '/', outfit: 'scarf');
      await settle(tester, byId('home-week'));
      await expectSoundLayout(tester, reason: 'OF3 $c');
      if (!shoots(c)) return;
      await expectLayoutGolden(
        tester,
        c,
        screen: 'home',
        state: 'outfit',
        stateId: 'OF3',
      );
    });
  }
}
