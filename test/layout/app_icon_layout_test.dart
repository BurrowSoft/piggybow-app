import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/features/app_icon/app_icon.dart';
import 'package:piggybow/features/me/app_icon_picker.dart';
import 'package:piggybow/features/plus/fake_plus_store.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';

import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

/// Feature 44, the app icon, through the layout matrix in every language
/// the app ships: the picker without Plus (a "Plus" beside three icons, and
/// the Android line), every name beside its picture; and Me's row once Plus
/// has ended with Delighted chosen. And the picker's safety net: a name too
/// wide to sit beside its picture goes under it, whole.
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

  const country = {'en': 'US', 'de': 'DE', 'es': 'ES', 'fr': 'FR', 'pt': 'BR'};

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// Me, in a build with Plus and with Plus off, on a phone in [locale].
  Future<void> open(
    WidgetTester tester,
    LayoutCase c, {
    required String locale,
    String? stored,
  }) async {
    setLayout(tester, c);
    final app = TestApp(
      shippedLocales: AppConfig.shippedLanguages,
      // The phone's language: the app follows it.
      deviceLanguage: locale,
      deviceLocaleName: '${locale}_${country[locale]}',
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
    await tester.pumpAndSettle();
  }

  /// The picker, open, in [l10n]'s language.
  Future<void> openPicker(WidgetTester tester, AppLocalizations l10n) async {
    await tester.tapId('me-app-icon');
    tester.expectScreen('app-icon-sheet');
    expect(
      find.descendant(
        of: byId('app-icon-sheet'),
        matching: find.text(l10n.meAppIcon),
      ),
      findsOneWidget,
      reason: 'the picker in ${l10n.localeName}',
    );
  }

  Rect pictureOf(WidgetTester tester, AppIcon icon) => tester.getRect(
    find.descendant(
      of: byId(appIconRowId(icon)),
      matching: find.byType(SvgPicture),
    ),
  );

  Rect nameOf(WidgetTester tester, AppLocalizations l10n, AppIcon icon) =>
      tester.getRect(
        find.descendant(
          of: byId(appIconRowId(icon)),
          matching: find.text(appIconName(l10n, icon)),
        ),
      );

  /// The checks on the whole sheet, scrolled top to bottom.
  Future<void> checkScrolled(WidgetTester tester, String state) async {
    final list = find
        .descendant(of: byId('app-icon-sheet'), matching: find.byType(Scrollable))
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
  }

  for (final locale in AppConfig.shippedLanguages) {
    final l10n = lookupAppLocalizations(Locale(locale));
    for (final c in layoutCases) {
      testWidgets('AI1 the picker without Plus, on Android ($locale, $c)', (
        tester,
      ) async {
        await open(tester, c, locale: locale);
        await openPicker(tester, l10n);
        expect(byId('app-icon-android-note'), findsOneWidget);
        // Every row alike: each name beside its picture, never under it.
        for (final icon in AppIcon.values) {
          expect(
            nameOf(tester, l10n, icon).left,
            greaterThan(pictureOf(tester, icon).right),
            reason: '"${appIconName(l10n, icon)}" beside its picture ($locale, $c)',
          );
        }
        await checkScrolled(tester, 'AI1 $locale');
      });

      testWidgets("AI2 Me's row after Plus ended, Delighted chosen ($locale, $c)", (
        tester,
      ) async {
        await open(tester, c, locale: locale, stored: 'delighted');
        expect(
          find.descendant(
            of: byId('me-app-icon'),
            matching: find.text(l10n.meAppIconComesBack(l10n.appIconDelighted)),
          ),
          findsOneWidget,
          reason: 'the row in $locale',
        );
        await expectSoundLayout(tester, reason: 'AI2 $locale');
      });
    }
  }

  testWidgets(
    'AI4 a name too wide to sit beside its picture goes under it, whole '
    '(320 dp, text ×2.4)',
    (tester) async {
      final en = lookupAppLocalizations(const Locale('en'));
      await open(
        tester,
        const LayoutCase(320, 2.4, Brightness.light),
        locale: 'en',
      );
      await openPicker(tester, en);
      final picture = pictureOf(tester, AppIcon.delighted);
      final name = nameOf(tester, en, AppIcon.delighted);
      expect(name.top, greaterThanOrEqualTo(picture.bottom), reason: 'under it');
      expect(name.left, picture.left, reason: 'lined up with it');
      // Happy, the shortest, still fits beside its picture.
      expect(
        nameOf(tester, en, AppIcon.happy).left,
        greaterThan(pictureOf(tester, AppIcon.happy).right),
      );
      await checkScrolled(tester, 'AI4');
    },
  );
}
