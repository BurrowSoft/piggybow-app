@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/features/pig/pig_view.dart';
import 'package:piggybow/fixtures/launch_fixture.dart';
import 'package:piggybow/pig/pig_mood.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import '../helpers/goldens.dart';

/// Feature 7, the pig's face after a spend: Home on the store screenshots'
/// journal (STORE1, the pig happy), right after a spend that felt "Worth it"
/// was added with its +: the delighted pig, its line and "Added", within the
/// 3 seconds; 360 dp at text ×1, light and dark.
void main() {
  setUpAll(loadAppFonts);

  for (final brightness in Brightness.values) {
    final appearance = brightness == Brightness.dark ? 'dark' : 'light';
    testWidgets('FW1 Home at the delighted moment after "Worth it", '
        '$appearance', (tester) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 780 * 3);
      addTearDown(tester.view.reset);
      final fixture = LaunchFixture.byId('STORE1', '{"cases": []}');
      final app = TestApp(currency: 'USD', clock: fixture.clock)
        ..prefs.appearance = appearance;
      await tester.runAsync(app.openJournal);
      expect(await tester.runAsync(() => fixture.write(app.journal)), isNull);
      await app.pump(tester);
      for (var k = 0; k < 40 && byId('home-pig-line').evaluate().isEmpty; k++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      PigMood face() => tester.widget<PigView>(find.byType(PigView)).mood;
      expect(face(), PigMood.happy, reason: "the week's face before");

      await tester.tapId('home-add');
      await tester.enterId('add-amount', '12');
      await tester.tapId('add-cat-food');
      await tester.tapId('add-feel-worth');
      // Add, and the sheet closing onto Home: well within the 3 s.
      await tester.tapId('add-submit');
      expect(face(), PigMood.delighted);
      expect(find.text('Worth it. Nice!'), findsOneWidget);
      expect(find.text('Added'), findsOneWidget);
      await expectGolden(
        tester,
        find.byType(MaterialApp),
        screen: 'home',
        state: 'worth-moment',
        stateId: 'FW1',
        brightness: brightness,
        width: 360,
        textScale: 1,
      );
      expect(face(), PigMood.delighted, reason: 'still the moment');
    });
  }
}
