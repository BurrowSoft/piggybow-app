@Tags(['golden'])
library;

import 'package:flutter/material.dart' show Brightness, Locale, Localizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';

import '../app_lock_test.dart' show FakeBiometrics;
import '../helpers.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';

/// Me → App lock as a page of its own: a margin at the sides, the round
/// back to Me, and every word whole in German and French at 320 dp, text ×2
/// (AL1, a golden of its top in each). Its English golden with the lock on
/// is CP1 (pin_change_layout_test).
void main() {
  setUpAll(loadAppFonts);

  /// Me → App lock, the lock on with a PIN (or off, [on] false), in case
  /// [c], with [chosen] in Me → Language.
  Future<void> open(
    WidgetTester tester,
    LayoutCase c, {
    String? chosen,
    bool on = true,
  }) async {
    setLayout(tester, c);
    final lock = AppLock(
      store: MemorySecretStore(),
      biometrics: FakeBiometrics()..has = false,
      firstRun: MemoryFirstRunMarker(),
      iterations: 50,
    );
    if (on) await tester.runAsync(() => lock.setPin('2468'));
    final app = TestApp(
      appLock: lock,
      shippedLocales: AppConfig.shippedLanguages,
      chosenLocale: chosen,
    )..prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    await app.pump(tester, location: '/me/lock');
    for (var i = 0; i < 40 && byId('me-lock-screen').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    tester.expectScreen('me-lock-screen');
  }

  for (final c in layoutCases) {
    testWidgets('AL2 Me → App lock: a margin at both sides, the round back '
        '($c)', (tester) async {
      await open(tester, c);
      expect(byId('me-lock-back'), findsOneWidget);
      final width = tester.getSize(byId('me-lock-screen')).width;
      for (final id in [
        'me-app-lock',
        'me-lock-change',
        'me-lock-after-immediately',
      ]) {
        await tester.revealId(id);
        final r = tester.getRect(byId(id));
        expect(r.left, greaterThanOrEqualTo(16), reason: '$id: left margin');
        expect(
          r.right,
          lessThanOrEqualTo(width - 16),
          reason: '$id: right margin',
        );
      }
    });
  }

  testWidgets('AL3 the round back returns to Me', (tester) async {
    await open(tester, const LayoutCase(360, 1, Brightness.light));
    await tester.tapId('me-lock-back');
    await tester.pumpAndSettle();
    tester.expectScreen('me-screen');
    expect(byId('me-lock-screen'), findsNothing);
  });

  testWidgets("AL5 turning the lock on: the setup's back names App lock, "
      'where it returns', (tester) async {
    await open(tester, const LayoutCase(360, 1, Brightness.light), on: false);
    final l10n = lookupAppLocalizations(const Locale('en'));
    await tester.tapId('me-app-lock');
    await tester.pumpAndSettle();
    tester.expectScreen('pin-setup-screen');
    expect(byId('pin-setup-back'), findsOneWidget);
    expect(
      find.byTooltip(l10n.navBackTo(l10n.meLock)),
      findsOneWidget,
      reason: 'Back to App lock',
    );
    await tester.tapId('pin-setup-back');
    await tester.pumpAndSettle();
    tester.expectScreen('me-lock-screen');
  });

  // German and French at the narrowest width and the largest text: the
  // title, the switch, Change PIN and every "Lock after" choice whole.
  const tight = LayoutCase(320, 2, Brightness.light);
  for (final lang in ['de', 'fr']) {
    final l10n = lookupAppLocalizations(Locale(lang));

    testWidgets('AL1 in $lang: Me → App lock fits ($tight)', (tester) async {
      await open(tester, tight, chosen: lang);
      expect(
        Localizations.localeOf(tester.element(byId('me-lock-screen'))),
        Locale(lang),
      );
      expect(find.text(l10n.meLock), findsWidgets, reason: 'the title');
      await expectSoundLayout(tester, reason: 'AL1 $lang, top');
      await expectLayoutGolden(
        tester,
        tight,
        screen: 'me',
        state: 'lock-on-$lang',
        stateId: 'AL1',
      );
      await tester.revealId('me-lock-after-fiveMinutes');
      expect(find.text(l10n.lock5Min), findsOneWidget);
      await expectSoundLayout(tester, reason: 'AL1 $lang, end');
    });
  }
}
