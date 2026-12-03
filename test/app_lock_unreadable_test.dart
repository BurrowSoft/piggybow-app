import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';

import 'app_lock_test.dart' show FakeBiometrics;
import 'helpers.dart';

/// Secrets as an iPhone keeps them: what's there can't be
/// read while the phone is locked, and nothing can be written.
class _LockedPhoneStore extends MemorySecretStore {
  bool locked = false;
  bool writesFail = false;

  @override
  Future<String?> read(String key) async {
    if (locked && values.containsKey(key)) throw SecretUnavailable(key);
    return super.read(key);
  }

  @override
  Future<void> write(String key, String value) async {
    if (writesFail) throw const FileSystemException('not written');
    await super.write(key, value);
  }
}

/// The app lock fails closed. A PIN that's there but can't be
/// read locks (never "no PIN"), and is read again back in the app; a PIN
/// check that can't read it, or can't keep its count, says "couldn't check
/// just now" and is never a wrong attempt.
void main() {
  late _LockedPhoneStore store;
  setUp(() => store = _LockedPhoneStore());

  AppLock lock() => AppLock(
    store: store,
    biometrics: FakeBiometrics()..has = false,
    firstRun: MemoryFirstRunMarker(),
    iterations: 50,
  );

  /// A start that can't read the PIN; load must not throw.
  Future<AppLock> startedLocked() async {
    await lock().setPin('2468');
    store.locked = true;
    final l = lock();
    try {
      await l.load();
    } on SecretUnavailable {
      fail('load threw: a PIN that cannot be read must lock, not fail');
    }
    return l;
  }

  /// A start that read the PIN: on and locked.
  Future<AppLock> started() async {
    await lock().setPin('2468');
    final l = lock();
    await l.load();
    return l;
  }

  test("a PIN that's there but can't be read at the start: on and locked, never off", () async {
    final l = await startedLocked();
    expect(l.enabled, isTrue);
    expect(l.locked, isTrue);
  });

  test('back in the app once it can be read: the lock reads it, and the PIN opens it', () async {
    final l = await startedLocked();
    store.locked = false;
    l.wentAway();
    l.cameBack();
    await pumpEventQueue();
    expect(l.locked, isTrue);
    expect(await l.unlockWithPin('2468'), isTrue);
    expect(l.locked, isFalse);
  });

  test("a PIN check that can't read the PIN: no, \"couldn't check\", and never a wrong attempt", () async {
    final l = await started();
    store.locked = true;
    for (var i = 0; i < 10; i++) {
      expect(await l.unlockWithPin('2468'), isFalse);
      expect(l.couldNotCheck, isTrue);
    }
    expect(l.waitRemaining, isNull, reason: 'none of them counted');
    store.locked = false;
    expect(await l.unlockWithPin('0000'), isFalse);
    expect(l.couldNotCheck, isFalse, reason: 'a real wrong PIN');
    expect(await l.unlockWithPin('2468'), isTrue);
  });

  test("a wrong PIN whose count can't be kept: no crash, and not counted", () async {
    final l = await started();
    store.writesFail = true;
    for (var i = 0; i < 10; i++) {
      expect(await l.unlockWithPin('0000'), isFalse);
      expect(l.couldNotCheck, isTrue);
    }
    expect(l.waitRemaining, isNull);
    store.writesFail = false;
    expect(await l.unlockWithPin('2468'), isTrue);
  });

  testWidgets("the lock screen: \"Couldn't check just now\" where \"Wrong PIN\" goes, and the lock stays", (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final l10n = lookupAppLocalizations(const Locale('en'));
    final l = lock();
    await tester.runAsync(() => l.setPin('2468'));
    l.lockNow();
    final app = TestApp(appLock: l);
    await app.pump(tester);
    for (var i = 0; i < 100 && byId('lock-screen').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    tester.expectScreen('lock-screen');
    store.locked = true;
    for (final digit in '2468'.split('')) {
      await tester.tap(byId('pin-key-$digit'));
      await tester.pump();
    }
    await tester.tap(byId('pin-key-ok'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(find.text(l10n.lockReadRetry), findsOneWidget);
    expect(find.text(l10n.lockWrongPin), findsNothing);
    tester.expectScreen('lock-screen');
  });
}
