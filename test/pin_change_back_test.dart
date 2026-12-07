import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';

import 'app_lock_test.dart' show FakeBiometrics;
import 'helpers.dart';

/// Change PIN is opened from Me → App lock and goes back there: its back
/// says so ("Back to App lock"): its tooltip, which is also its spoken name.
void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  testWidgets("Change PIN's back names App lock, and returns there", (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final lock = AppLock(
      store: MemorySecretStore(),
      biometrics: FakeBiometrics()..has = false,
      firstRun: MemoryFirstRunMarker(),
      iterations: 50,
    );
    await tester.runAsync(() => lock.setPin('2468'));
    final app = TestApp(appLock: lock);
    await tester.runAsync(app.openJournal);
    await app.pump(tester, location: '/me');
    for (var i = 0; i < 40 && byId('me-happy').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.tapId('me-lock');
    tester.expectScreen('me-lock-screen');
    await tester.tapId('me-lock-change');
    tester.expectScreen('pin-change-screen');

    expect(byId('pin-change-back'), findsOneWidget);
    expect(
      find.byTooltip(l10n.navBackTo(l10n.meLock)),
      findsOneWidget,
      reason: 'Back to App lock',
    );

    await tester.tapId('pin-change-back');
    await tester.pumpAndSettle();
    tester.expectScreen('me-lock-screen');
    expect(byId('pin-change-screen'), findsNothing);
  });
}
