@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/fit_text.dart';
import 'package:piggybow/features/plus/fake_plus_store.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';
import 'package:piggybow/features/plus/plus_store.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

/// F-APPBAR-FIT. Every app bar title is an [AppBarTitle]: one line, all of
/// it, in German and French at 320 dp with text ×2. The pages with one way
/// in have the round back that says where it goes (decision 152); the two
/// with several ways in (a category, the currency) keep the plain back for
/// now (F-BACK-MULTI). New goldens: privacy, currency, a category (AF1-3).
void main() {
  setUpAll(loadAppFonts);

  const withPlus = AppConfig(flavor: Flavor.staging, plusEnabled: true);

  /// The app at [location] with Plus on (Patterns and categories are Plus
  /// perks), one category of its own, in case [c] and language [lang].
  Future<TestApp> open(
    WidgetTester tester,
    LayoutCase c,
    String location, {
    String? lang,
  }) async {
    setLayout(tester, c);
    final store = FakePlusStore()
      ..owns = const [PlusProof(token: 't1', productId: plusPlayProductId)];
    final plus = PlusEntitlement(
      store: store,
      hint: MemoryPlusHint(),
      clock: testClock,
    );
    final app = TestApp(
      currency: 'USD',
      config: withPlus,
      plus: plus,
      shippedLocales: AppConfig.shippedLanguages,
      chosenLocale: lang,
    )..prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    await tester.runAsync(
      () => app.journal.putCustomCategory(
        CustomCategory(
          id: 'c:bubble',
          name: 'Bubble tea',
          icon: CategoryIcon.drinks,
          createdAt: testClock.nowUtc(),
        ),
      ),
    );
    await tester.runAsync(plus.refresh);
    await app.pump(tester, location: location);
    await tester.pumpAndSettle();
    return app;
  }

  /// The pages with an app bar: where each is, its screen id, its title.
  /// The currency picker is pushed from Me's row, not a route.
  final pages = <({String id, String? location, String Function(AppLocalizations) title})>[
    (id: 'home-screen', location: '/home', title: (l) => l.tabHome),
    (id: 'categories-screen', location: '/me/categories', title: (l) => l.categoriesTitle),
    (id: 'category-edit-screen', location: '/category/new', title: (l) => l.categoryNewTitle),
    (id: 'category-edit-screen', location: '/category/c%3Abubble', title: (l) => l.categoryEditTitle),
    (id: 'currency-screen', location: null, title: (l) => l.currencyTitle),
    (id: 'me-privacy-screen', location: '/me/privacy', title: (l) => l.privacyTitle),
    (id: 'reached-goals-screen', location: '/me/reached', title: (l) => l.reachedGoalsTitle),
    (id: 'patterns-screen', location: '/summary/patterns', title: (l) => l.sumPatterns),
  ];

  /// Me → Currency: the picker, pushed from Me's row.
  Future<void> openCurrency(WidgetTester tester) async {
    await tester.tapId('me-currency');
    for (var i = 0; i < 40 && byId('currency-screen').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Future<void> show(
    WidgetTester tester,
    LayoutCase c,
    ({String id, String? location, String Function(AppLocalizations) title}) p, {
    String? lang,
  }) async {
    await open(tester, c, p.location ?? '/me', lang: lang);
    if (p.location == null) await openCurrency(tester);
    tester.expectScreen(p.id);
  }

  /// [title] in an [AppBarTitle] of [screen]'s app bar: one line, inside
  /// the bar, clear of the back.
  void titleFits(WidgetTester tester, String screen, String title, String why) {
    final inBar = find.descendant(
      of: find.descendant(of: byId(screen), matching: find.byType(AppBar)),
      matching: find.byType(AppBarTitle),
    );
    expect(inBar, findsOneWidget, reason: '$why: an AppBarTitle');
    expect(
      find.descendant(of: inBar, matching: find.text(title)),
      findsOneWidget,
      reason: '$why: its title',
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: inBar, matching: find.byType(RichText)).first,
    );
    expect(paragraph.didExceedMaxLines, isFalse, reason: '$why: one line');
    final bar = tester.getRect(
      find.descendant(of: byId(screen), matching: find.byType(AppBar)),
    );
    // As drawn: getRect goes through the FittedBox's scale.
    final drawn = tester.getRect(
      find.descendant(of: inBar, matching: find.byType(RichText)).first,
    );
    expect(drawn.right, lessThanOrEqualTo(bar.right + 0.5), reason: '$why: inside the bar');
    expect(drawn.bottom, lessThanOrEqualTo(bar.bottom + 0.5), reason: '$why: inside the bar');
    final back = find.descendant(
      of: find.descendant(of: byId(screen), matching: find.byType(AppBar)),
      matching: find.byType(IconButton),
    );
    if (back.evaluate().isNotEmpty) {
      expect(
        drawn.left,
        greaterThanOrEqualTo(tester.getRect(back.first).right - 0.5),
        reason: '$why: clear of the back',
      );
    }
  }

  const tight = LayoutCase(320, 2, Brightness.light);
  for (final lang in ['de', 'fr']) {
    final l10n = lookupAppLocalizations(Locale(lang));
    for (final p in pages) {
      testWidgets('AF0 in $lang: ${p.location ?? 'Me → Currency'}, its title '
          'on one line ($tight)', (tester) async {
        await show(tester, tight, p, lang: lang);
        titleFits(tester, p.id, p.title(l10n), '$lang ${p.id}');
      });
    }

    testWidgets('AF1 in $lang: Me → Your privacy ($tight)', (tester) async {
      await open(tester, tight, '/me/privacy', lang: lang);
      tester.expectScreen('me-privacy-screen');
      await expectLayoutGolden(tester, tight, screen: 'privacy', state: lang, stateId: 'AF1');
    });

    testWidgets('AF2 in $lang: Me → Currency ($tight)', (tester) async {
      await open(tester, tight, '/me', lang: lang);
      await openCurrency(tester);
      tester.expectScreen('currency-screen');
      await expectLayoutGolden(tester, tight, screen: 'currency', state: lang, stateId: 'AF2');
    });

    testWidgets('AF3 in $lang: a category of your own, edited ($tight)', (tester) async {
      await open(tester, tight, '/category/c%3Abubble', lang: lang);
      tester.expectScreen('category-edit-screen');
      expect(find.text(l10n.categoryEditTitle), findsOneWidget);
      await expectLayoutGolden(tester, tight, screen: 'category-edit', state: 'edit-$lang', stateId: 'AF3');
    });
  }

  // The round back on the pages with one way in: "Back to X", and it goes
  // there.
  final en = lookupAppLocalizations(const Locale('en'));
  const wide = LayoutCase(360, 1, Brightness.light);
  for (final b in [
    (from: '/me/categories', screen: 'categories-screen', id: 'categories-back', to: en.tabMe, parent: 'me-screen'),
    (from: '/me/privacy', screen: 'me-privacy-screen', id: 'me-privacy-back', to: en.tabMe, parent: 'me-screen'),
    (from: '/me/reached', screen: 'reached-goals-screen', id: 'reached-goals-back', to: en.tabMe, parent: 'me-screen'),
    (from: '/summary/patterns', screen: 'patterns-screen', id: 'patterns-back', to: en.tabSummary, parent: 'summary-screen'),
  ]) {
    testWidgets('AF4 ${b.from}: "Back to ${b.to}", and back there', (tester) async {
      await open(tester, wide, b.from);
      tester.expectScreen(b.screen);
      expect(
        find.descendant(of: byId(b.id), matching: find.byTooltip(en.navBackTo(b.to))),
        findsOneWidget,
        reason: 'Back to ${b.to}',
      );
      await tester.tapId(b.id);
      await tester.pumpAndSettle();
      tester.expectScreen(b.parent);
      expect(byId(b.screen), findsNothing);
    });
  }

  // The two with several ways in keep the plain back (F-BACK-MULTI).
  for (final p in [
    (location: '/category/new', screen: 'category-edit-screen'),
    (location: null, screen: 'currency-screen'),
  ]) {
    testWidgets('AF5 ${p.location ?? 'Me → Currency'}: the plain back, for now',
        (tester) async {
      await open(tester, wide, p.location ?? '/me');
      if (p.location == null) await openCurrency(tester);
      tester.expectScreen(p.screen);
      expect(
        find.descendant(of: byId(p.screen), matching: find.byType(BackButton)),
        findsOneWidget,
      );
    });
  }
}
