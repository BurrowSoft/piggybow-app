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
/// with several ways in (a category, the currency) say it when the caller
/// names it, else keep the plain back (F-BACK-MULTI). New goldens: privacy,
/// currency, a category (AF1-3).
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

  /// The pages with an app bar: where each is (a route, then a tap on
  /// [tap] there when it's pushed from a row, as a person reaches it: a
  /// pushed page has something to go back to), its screen id, its title.
  final pages = <({String id, String location, String? tap, String Function(AppLocalizations) title})>[
    (id: 'home-screen', location: '/home', tap: null, title: (l) => l.tabHome),
    (id: 'categories-screen', location: '/me/categories', tap: null, title: (l) => l.categoriesTitle),
    (id: 'category-edit-screen', location: '/me/categories', tap: 'categories-add', title: (l) => l.categoryNewTitle),
    (id: 'category-edit-screen', location: '/me/categories', tap: 'categories-custom-1', title: (l) => l.categoryEditTitle),
    (id: 'currency-screen', location: '/me', tap: 'me-currency', title: (l) => l.currencyTitle),
    (id: 'me-privacy-screen', location: '/me/privacy', tap: null, title: (l) => l.privacyTitle),
    (id: 'reached-goals-screen', location: '/me/reached', tap: null, title: (l) => l.reachedGoalsTitle),
    (id: 'patterns-screen', location: '/summary/patterns', tap: null, title: (l) => l.sumPatterns),
  ];

  /// [tap], then [screen] let open (Me's store works on real time). A
  /// category's row is tapped on its name: in German and French at text ×2
  /// its hide switch can take the row's middle.
  Future<void> push(WidgetTester tester, String tap, String screen) async {
    if (tap.startsWith('categories-custom-')) {
      await tester.revealId(tap);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: byId(tap), matching: find.text('Bubble tea')),
      );
    } else {
      await tester.tapId(tap);
    }
    for (var i = 0; i < 40 && byId(screen).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Future<void> show(
    WidgetTester tester,
    LayoutCase c,
    ({String id, String location, String? tap, String Function(AppLocalizations) title}) p, {
    String? lang,
  }) async {
    await open(tester, c, p.location, lang: lang);
    if (p.tap case final tap?) await push(tester, tap, p.id);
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
      testWidgets('AF0 in $lang: ${p.location}${p.tap == null ? '' : ' → ${p.tap}'}, its title '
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
      await push(tester, 'me-currency', 'currency-screen');
      tester.expectScreen('currency-screen');
      await expectLayoutGolden(tester, tight, screen: 'currency', state: lang, stateId: 'AF2');
    });

    testWidgets('AF3 in $lang: a category of your own, edited ($tight)', (tester) async {
      await open(tester, tight, '/me/categories', lang: lang);
      await push(tester, 'categories-custom-1', 'category-edit-screen');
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

  // The two with several ways in (F-BACK-MULTI): the caller names where back
  // goes. From Categories, "Back to Categories"; from Me, "Back to Me"; and
  // it goes there.
  for (final p in [
    (location: '/me/categories', tap: 'categories-add', screen: 'category-edit-screen', id: 'category-edit-back', to: en.categoriesTitle, parent: 'categories-screen'),
    (location: '/me/categories', tap: 'categories-custom-1', screen: 'category-edit-screen', id: 'category-edit-back', to: en.categoriesTitle, parent: 'categories-screen'),
    (location: '/me', tap: 'me-currency', screen: 'currency-screen', id: 'currency-back', to: en.tabMe, parent: 'me-screen'),
  ]) {
    testWidgets('AF5 ${p.location} → ${p.tap}: "Back to ${p.to}", and back '
        'there', (tester) async {
      await open(tester, wide, p.location);
      await push(tester, p.tap, p.screen);
      tester.expectScreen(p.screen);
      expect(
        find.descendant(of: byId(p.id), matching: find.byTooltip(en.navBackTo(p.to))),
        findsOneWidget,
        reason: 'Back to ${p.to}',
      );
      expect(
        find.descendant(of: byId(p.screen), matching: find.byType(BackButton)),
        findsNothing,
      );
      await tester.tapId(p.id);
      await tester.pumpAndSettle();
      tester.expectScreen(p.parent);
      expect(byId(p.screen), findsNothing);
    });
  }

  // From the Add sheet, the plain back: back to what you were doing (UX's
  // call). A caller that names nothing keeps it.
  testWidgets('AF6 the Add sheet → Add category: the plain back', (tester) async {
    await open(tester, wide, '/home');
    await tester.tapId('home-add');
    await tester.enterId('add-amount', '45');
    await push(tester, 'add-cat-add', 'category-edit-screen');
    tester.expectScreen('category-edit-screen');
    expect(byId('category-edit-back'), findsNothing);
    expect(
      find.descendant(of: byId('category-edit-screen'), matching: find.byType(BackButton)),
      findsOneWidget,
    );
  });
}
