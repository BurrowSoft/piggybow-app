// Goldens: "Your suggestions" (a Plus perk), at 320 dp ×2, light and dark,
// for the visual look: empty, sent, with replies and a restored one to
// read, each line a send can end with (the text kept in the box), restored
// ones alone with their line, "Deleted." with Undo, and Me's row with its
// dot.
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/features/plus/fake_plus_store.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';
import 'package:piggybow/features/plus/plus_store.dart';
import 'package:piggybow/suggestions/suggestion.dart';
import 'package:piggybow/suggestions/suggestions.dart';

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

  const owned = PlusProof(token: 't1', productId: plusPlayProductId);
  const withPlus = AppConfig(flavor: Flavor.staging, plusEnabled: true);

  final items = [
    Suggestion(
      id: 's2',
      body: 'Could the weekly plan show how much is left for each day?',
      createdAt: DateTime.utc(2026, 9, 30, 3),
    ),
    Suggestion(
      id: 's1',
      body: 'A dark theme with a little more colour, please.',
      createdAt: DateTime.utc(2026, 9, 28, 3),
      reply: 'Thank you for this! Darker themes are on our list, and we will '
          'tell you here when they come.',
      repliedAt: DateTime.utc(2026, 9, 29, 3),
    ),
  ];
  final restored = [
    Suggestion(
      id: 'old',
      body: 'Sent from my old phone.',
      createdAt: DateTime.utc(2026, 8, 12, 3),
      reply: 'Thanks, noted.',
      repliedAt: DateTime.utc(2026, 8, 13, 3),
    ),
  ];

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    LayoutCase c,
    FakeSuggestions suggestions, {
    String location = '/me/suggestions',
  }) async {
    setLayout(tester, c);
    final app = TestApp(
      config: withPlus,
      plus: PlusEntitlement(
        store: FakePlusStore()..owns = const [owned],
        hint: MemoryPlusHint(),
        clock: testClock,
      ),
      suggestions: suggestions,
    )..prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    await app.pump(tester, location: location);
    await settle(tester, byId(location == '/me' ? 'me-happy' : 'suggest-screen'));
  }

  Future<void> sendEnding(WidgetTester tester, SendOutcome outcome, FakeSuggestions s) async {
    s.outcome = outcome;
    await tester.enterId('suggest-box', 'Bigger numbers on Home, please.');
    await tester.tapId('suggest-send');
  }

  Finder screenList() => find
      .descendant(of: byId('suggest-screen'), matching: find.byType(Scrollable))
      .first;

  for (final c in layoutCases.where((c) => c.takesGolden)) {
    testWidgets('SG1 empty ($c)', (tester) async {
      await open(tester, c, FakeSuggestions());
      await expectSoundLayout(tester, reason: 'SG1');
      await expectLayoutGoldens(tester, c, screenList(), screen: 'suggestions', state: 'empty', stateId: 'SG1');
    });

    testWidgets('SG2 sent ($c)', (tester) async {
      final s = FakeSuggestions();
      await open(tester, c, s);
      await sendEnding(tester, SendOutcome.sent, s);
      await expectSoundLayout(tester, reason: 'SG2');
      await expectLayoutGoldens(tester, c, screenList(), screen: 'suggestions', state: 'sent', stateId: 'SG2');
    });

    testWidgets('SG3 replies and a restored one ($c)', (tester) async {
      await open(tester, c, FakeSuggestions(items: items, kept: restored));
      await expectSoundLayout(tester, reason: 'SG3');
      await expectLayoutGoldens(tester, c, screenList(), screen: 'suggestions', state: 'replies', stateId: 'SG3');
    });

    for (final (id, outcome, state) in [
      ('SG4', SendOutcome.used, 'limit'),
      ('SG5', SendOutcome.cap, 'busy-day'),
      ('SG6', SendOutcome.off, 'short-break'),
      ('SG7', SendOutcome.offline, 'no-network'),
    ]) {
      testWidgets('$id not sent: ${outcome.name} ($c)', (tester) async {
        final s = FakeSuggestions(items: items);
        await open(tester, c, s);
        await sendEnding(tester, outcome, s);
        // No caret; the line and the kept text in the middle.
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(tester.element(byId('suggest-message')), alignment: 0.5);
        await tester.pumpAndSettle();
        await expectSoundLayout(tester, reason: id);
        await expectLayoutGolden(tester, c, screen: 'suggestions', state: state, stateId: id);
      });
    }

    testWidgets('SG10 restored ones only, with their line ($c)', (tester) async {
      await open(tester, c, FakeSuggestions(kept: restored));
      await expectSoundLayout(tester, reason: 'SG10');
      await expectLayoutGoldens(tester, c, screenList(), screen: 'suggestions', state: 'restored', stateId: 'SG10');
    });

    testWidgets('SG11 "Deleted." with Undo ($c)', (tester) async {
      await open(tester, c, FakeSuggestions(items: items));
      await tester.tapId('suggest-menu-s2');
      await tester.tapId('suggest-delete');
      await expectSoundLayout(tester, reason: 'SG11');
      await expectLayoutGolden(tester, c, screen: 'suggestions', state: 'deleted-undo', stateId: 'SG11');
    });

    testWidgets('SG8 Me with a reply waiting ($c)', (tester) async {
      final s = FakeSuggestions(items: items)
        ..replyTo('s1', 'Thanks!', DateTime.utc(2026, 9, 29, 3));
      await open(tester, c, s, location: '/me');
      await tester.revealId('me-suggest');
      await Scrollable.ensureVisible(tester.element(byId('me-suggest')), alignment: 0.5);
      await tester.pumpAndSettle();
      await expectSoundLayout(tester, reason: 'SG8');
      await expectLayoutGolden(tester, c, screen: 'me', state: 'suggest-reply-dot', stateId: 'SG8');
    });
  }
}
