// Goldens: feature 44, the app icon, at 320 dp ×2, light and dark: the
// picker without Plus on Android (the four pigs, a "Plus" beside three, the
// Android line), and Me's row once Plus has ended with Delighted chosen.
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/features/plus/fake_plus_store.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

void main() {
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

  /// Me, in a build with Plus and with Plus off, its App icon row in the
  /// middle of the screen.
  Future<void> open(WidgetTester tester, LayoutCase c, {String? stored}) async {
    setLayout(tester, c);
    final app = TestApp(
      config: const AppConfig(flavor: Flavor.staging, plusEnabled: true),
      plus: PlusEntitlement(
        store: FakePlusStore(),
        hint: MemoryPlusHint(),
        clock: testClock,
      ),
    )..prefs.appearance = c.appearance;
    if (stored != null) app.prefs.appIcon = stored;
    await tester.runAsync(app.openJournal);
    await app.pump(tester, location: '/me');
    await settle(tester, byId('me-screen'));
    await tester.revealId('me-app-icon');
    await Scrollable.ensureVisible(
      tester.element(byId('me-app-icon')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
  }

  for (final c in layoutCases.where((c) => c.takesGolden)) {
    testWidgets('AI1 the picker without Plus, on Android ($c)', (tester) async {
      await open(tester, c);
      await tester.tapId('me-app-icon');
      tester.expectScreen('app-icon-sheet');
      await expectSoundLayout(tester, reason: 'AI1');
      await expectLayoutGoldens(
        tester,
        c,
        find
            .descendant(
              of: byId('app-icon-sheet'),
              matching: find.byType(Scrollable),
            )
            .first,
        screen: 'me',
        state: 'app-icon-picker',
        stateId: 'AI1',
      );
    });

    testWidgets("AI2 Me's row after Plus ended, Delighted chosen ($c)", (
      tester,
    ) async {
      await open(tester, c, stored: 'delighted');
      await expectSoundLayout(tester, reason: 'AI2');
      await expectLayoutGolden(
        tester,
        c,
        screen: 'me',
        state: 'app-icon-ended',
        stateId: 'AI2',
      );
    });
  }
}
