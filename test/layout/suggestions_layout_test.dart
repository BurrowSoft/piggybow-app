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

/// "Your suggestions" in every layout case: empty,
/// sent, with replies and a read-only restored one, each line a send can
/// end with (the text kept in the box), the ⋮ menu, restored ones alone
/// with their line, "Deleted." with Undo, and Me's row with its dot; then
/// its fullest states in each language added beside English.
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

  /// A long suggestion and a long reply, plain words only.
  final items = [
    Suggestion(
      id: 's2',
      body: 'Could the weekly plan show how much is left for each day of the '
          'week, so I can see it at a glance from Home?',
      createdAt: DateTime.utc(2026, 9, 30, 3),
    ),
    Suggestion(
      id: 's1',
      body: 'A dark theme with a little more colour, please.',
      createdAt: DateTime.utc(2026, 9, 28, 3),
      reply: 'Thank you for this! Darker themes are on our list for the next '
          'months, and we will tell you here when they come.',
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

  /// The checks on the whole of [screenId]'s list, scrolled top to bottom.
  /// Scrolls the screen's list until [f] is built and on screen: at large
  /// text it can be below the fold, where a lazy list builds nothing yet.
  Future<void> reveal(WidgetTester tester, Finder f) async {
    final list = find
        .descendant(of: byId('suggest-screen'), matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(f, 120, scrollable: list);
    await tester.pumpAndSettle();
  }

  Future<void> checkScrolled(
    WidgetTester tester,
    String screenId,
    String state,
  ) async {
    final list = find
        .descendant(of: byId(screenId), matching: find.byType(Scrollable))
        .first;
    final position = tester.state<ScrollableState>(list).position;
    position.jumpTo(0);
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await expectSoundLayout(
        tester,
        reason: '$state at ${position.pixels.round()}',
      );
      if (position.pixels >= position.maxScrollExtent) break;
      position.jumpTo(
        (position.pixels + position.viewportDimension * 0.7).clamp(
          0.0,
          position.maxScrollExtent,
        ),
      );
      await tester.pump();
    }
    position.jumpTo(0);
    await tester.pumpAndSettle();
  }

  Future<TestApp> open(
    WidgetTester tester,
    LayoutCase c,
    FakeSuggestions suggestions, {
    String location = '/me/suggestions',
    ({String code, String localeName, String country})? phone,
  }) async {
    setLayout(tester, c);
    final app = TestApp(
      shippedLocales: phone == null ? const ['en'] : AppConfig.shippedLanguages,
      deviceLanguage: phone?.code ?? 'en',
      deviceCountry: phone?.country ?? 'TH',
      deviceLocaleName: phone?.localeName ?? 'en_US',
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
    return app;
  }

  /// A send that ends with [outcome], its text typed first.
  Future<void> sendEnding(WidgetTester tester, SendOutcome outcome, FakeSuggestions s) async {
    s.outcome = outcome;
    await tester.enterId('suggest-box', 'Bigger numbers on Home, please.');
    await tester.tapId('suggest-send');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
  }

  for (final c in layoutCases) {
    testWidgets('SG1 empty ($c)', (tester) async {
      await open(tester, c, FakeSuggestions());
      await checkScrolled(tester, 'suggest-screen', 'SG1');
    });

    testWidgets('SG2 sent ($c)', (tester) async {
      final s = FakeSuggestions();
      await open(tester, c, s);
      await sendEnding(tester, SendOutcome.sent, s);
      await reveal(tester, find.text('Sent'));
      expect(find.text('Sent'), findsOneWidget);
      await checkScrolled(tester, 'suggest-screen', 'SG2');
    });

    testWidgets('SG3 replies, and one restored to read ($c)', (tester) async {
      await open(tester, c, FakeSuggestions(items: items, kept: restored));
      await checkScrolled(tester, 'suggest-screen', 'SG3');
    });

    for (final (id, outcome) in [
      ('SG4', SendOutcome.used),
      ('SG5', SendOutcome.cap),
      ('SG6', SendOutcome.off),
      ('SG7', SendOutcome.offline),
    ]) {
      testWidgets('$id not sent: ${outcome.name}, the text kept ($c)', (tester) async {
        final s = FakeSuggestions(items: items);
        await open(tester, c, s);
        await sendEnding(tester, outcome, s);
        expect(byId('suggest-message'), findsOneWidget);
        await checkScrolled(tester, 'suggest-screen', id);
      });
    }

    testWidgets('SG8 Me with a reply waiting ($c)', (tester) async {
      final s = FakeSuggestions(items: items)
        ..replyTo('s1', 'Thanks!', DateTime.utc(2026, 9, 29, 3));
      await open(tester, c, s, location: '/me');
      await tester.revealId('me-suggest');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('me-suggest-dot')), findsOneWidget);
      await checkScrolled(tester, 'me-screen', 'SG8');
    });

    testWidgets('SG9 the ⋮ menu ($c)', (tester) async {
      await open(tester, c, FakeSuggestions(items: items));
      await tester.tapId('suggest-menu-s2');
      await expectSoundLayout(tester, reason: 'SG9');
    });

    testWidgets('SG10 restored ones only, with their line ($c)', (tester) async {
      await open(tester, c, FakeSuggestions(kept: restored));
      await reveal(tester, byId('suggest-restored-note'));
      expect(byId('suggest-restored-note'), findsOneWidget);
      await checkScrolled(tester, 'suggest-screen', 'SG10');
    });

    testWidgets('SG11 "Deleted." with Undo ($c)', (tester) async {
      await open(tester, c, FakeSuggestions(items: items));
      await tester.tapId('suggest-menu-s2');
      await tester.tapId('suggest-delete');
      expect(byId('suggest-undo'), findsOneWidget);
      await expectSoundLayout(tester, reason: 'SG11');
    });
  }

  // Each language added beside English: the fullest state (replies, a
  // restored one, and the longest line a send can end with), light only.
  const phones = [
    (code: 'de', localeName: 'de_DE', country: 'DE'),
    (code: 'pt', localeName: 'pt_BR', country: 'BR'),
    (code: 'es', localeName: 'es_ES', country: 'ES'),
    (code: 'fr', localeName: 'fr_FR', country: 'FR'),
  ];
  for (final phone in phones) {
    for (final c in layoutCases.where((c) => c.brightness == Brightness.light)) {
      for (final outcome in [SendOutcome.cap, SendOutcome.off, SendOutcome.offline]) {
        testWidgets('SG3 ${phone.code}, ${outcome.name} ($c)', (tester) async {
          final s = FakeSuggestions(items: items, kept: restored);
          await open(tester, c, s, phone: phone);
          await sendEnding(tester, outcome, s);
          await checkScrolled(tester, 'suggest-screen', 'SG3 ${phone.code} ${outcome.name}');
        });
      }
      testWidgets('SG10 ${phone.code}, restored ones with their line ($c)', (tester) async {
        await open(tester, c, FakeSuggestions(kept: restored), phone: phone);
        await checkScrolled(tester, 'suggest-screen', 'SG10 ${phone.code}');
      });
      testWidgets('SG11 ${phone.code}, "Deleted." with Undo ($c)', (tester) async {
        await open(tester, c, FakeSuggestions(items: items), phone: phone);
        await tester.tapId('suggest-menu-s2');
        await tester.tapId('suggest-delete');
        await expectSoundLayout(tester, reason: 'SG11 ${phone.code}');
      });
      testWidgets('SG8 ${phone.code}, Me with a reply waiting ($c)', (tester) async {
        final s = FakeSuggestions(items: items)
          ..replyTo('s1', 'Thanks!', DateTime.utc(2026, 9, 29, 3));
        await open(tester, c, s, location: '/me', phone: phone);
        await tester.revealId('me-suggest');
        await expectSoundLayout(tester, reason: 'SG8 ${phone.code}');
      });
    }
  }
}
