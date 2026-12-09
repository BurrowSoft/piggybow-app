import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';

import 'app_lock_test.dart' show FakeBiometrics;
import 'helpers.dart';

const _hashKey = 'app_lock.pin_hash';
const _failsKey = 'app_lock.fails';

/// A stored PIN this app can't read (damaged, or from a newer version).
const _damaged = 'v9:not-a-pin';

/// Reads of the PIN fail while [closed] (a locked iPhone, a passing blip);
/// writes of the wrong-try count fail while [countFails] (a full disk).
class _BlipStore extends MemorySecretStore {
  bool closed = false;
  bool countFails = false;

  @override
  Future<String?> read(String key) async {
    if (closed && key == _hashKey) throw SecretUnavailable(key);
    return super.read(key);
  }

  @override
  Future<void> write(String key, String value) async {
    if (countFails && key == _failsKey) {
      throw const FileSystemException('not written');
    }
    await super.write(key, value);
  }
}

/// F-PIN-CORRUPT-INAPP: a stored PIN that can't be read left Change PIN and
/// Turn off app lock at "couldn't check" for good. Then, and only then, they
/// show the lock screen's "Forgot PIN?": the same dialog; the phone's own
/// screen lock, then a new PIN (Change PIN) or the lock off (Turn off), with
/// nothing else lost; or erase and start over. A blip that passes (the store
/// closed a moment, a count not kept) or a plain wrong PIN shows no link.
void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  // Erase sweeps the export cache: a real folder (as in lock_screen_test).
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  late Directory temp;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('pb_pin_corrupt');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (call) async => temp.path);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, null);
    temp.deleteSync(recursive: true);
  });

  /// Frames with real time between them (the wipe makes real file calls).
  Future<void> waitFor(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 100 && f.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// Me → App lock, the lock on with 2468 and one entry in the journal.
  Future<({AppLock lock, TestApp app})> onMeLock(
    WidgetTester tester, {
    required MemorySecretStore store,
    required FakeBiometrics bio,
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final lock = AppLock(
      store: store,
      biometrics: bio,
      firstRun: MemoryFirstRunMarker(),
      iterations: 50,
    );
    await tester.runAsync(() => lock.setPin('2468'));
    final app = TestApp(appLock: lock);
    await tester.runAsync(app.openJournal);
    await tester.runAsync(
      () => app.journal.addEntry(
        type: EntryType.saved,
        amountMinor: 1000,
        currency: 'THB',
        localDate: '2026-10-01',
      ),
    );
    await app.pump(tester, location: '/me');
    for (var i = 0; i < 40 && byId('me-happy').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.tapId('me-lock');
    tester.expectScreen('me-lock-screen');
    return (lock: lock, app: app);
  }

  /// [pin] on the pad's keys, then OK if the pad still holds it, and the
  /// check let finish.
  Future<void> typePin(WidgetTester tester, String pin) async {
    for (final digit in pin.split('')) {
      await tester.tap(byId('pin-key-$digit'));
      await tester.pump();
    }
    await tester.pinOk(pin.length);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Future<int> entryCount(WidgetTester tester, TestApp app) async =>
      (await tester.runAsync(app.journal.entries))!.length;

  /// The two pages, each opened from App lock.
  final pages = <String, Future<void> Function(WidgetTester)>{
    'Change PIN': (tester) async {
      await tester.tapId('me-lock-change');
      tester.expectScreen('pin-change-screen');
    },
    'Turn off app lock': (tester) async {
      await tester.tapId('me-app-lock');
      await tester.pumpAndSettle();
      tester.expectScreen('lock-off-screen');
    },
  };

  for (final MapEntry(key: page, value: open) in pages.entries) {
    group(page, () {
      testWidgets('a damaged stored PIN: "can\'t be read", and then the '
          'lock screen\'s "Forgot PIN?"', (tester) async {
        final store = MemorySecretStore();
        final s = await onMeLock(tester, store: store, bio: FakeBiometrics()..has = false);
        await open(tester);
        expect(find.text(l10n.lockChangeCurrent), findsOneWidget, reason: 'the pad is up');
        expect(byId('pin-forgot'), findsNothing, reason: 'nothing checked yet');
        store.values[_hashKey] = _damaged;
        await typePin(tester, '2468');
        expect(find.text(l10n.lockPinUnreadable), findsOneWidget);
        expect(find.text(l10n.lockReadRetry), findsNothing, reason: 'not "in a moment"');
        expect(byId('pin-forgot'), findsOneWidget);
        expect(
          find.descendant(of: byId('pin-forgot'), matching: find.text(l10n.lockForgot)),
          findsOneWidget,
          reason: "the lock screen's own words",
        );
        expect(s.lock.pinDamaged, isTrue);
        expect(store.values[_failsKey], isNot(contains('"count":1')), reason: 'no try counted');
      });

      for (final blip in ['the store closed a moment', 'the count not kept']) {
        testWidgets('$blip: "couldn\'t check", and no link', (tester) async {
          final store = _BlipStore();
          await onMeLock(tester, store: store, bio: FakeBiometrics()..has = false);
          await open(tester);
          if (blip == 'the store closed a moment') {
            store.closed = true;
            await typePin(tester, '2468');
          } else {
            store.countFails = true;
            await typePin(tester, '1111');
          }
          expect(find.text(l10n.lockReadRetry), findsOneWidget);
          expect(find.text(l10n.lockPinUnreadable), findsNothing);
          expect(byId('pin-forgot'), findsNothing);
          expect(find.text(l10n.lockForgot), findsNothing);
        });
      }

      testWidgets('a plain wrong PIN: "Wrong PIN", and no link', (tester) async {
        await onMeLock(tester, store: MemorySecretStore(), bio: FakeBiometrics()..has = false);
        await open(tester);
        await typePin(tester, '1111');
        expect(find.text(l10n.lockWrongPin), findsOneWidget);
        expect(byId('pin-forgot'), findsNothing);
      });

      testWidgets('Forgot PIN, then Cancel, or a screen lock not passed: '
          'nothing changes', (tester) async {
        final store = MemorySecretStore();
        final bio = FakeBiometrics()..has = false;
        final s = await onMeLock(tester, store: store, bio: bio);
        await open(tester);
        store.values[_hashKey] = _damaged;
        await typePin(tester, '2468');

        await tester.tapId('pin-forgot');
        expect(find.text(l10n.lockForgotTitle), findsOneWidget);
        expect(
          find.text(l10n.lockForgotBodyDeviceInApp),
          findsOneWidget,
          reason: 'true here: it confirms it\'s you',
        );
        expect(find.text(l10n.lockForgotBodyDevice), findsNothing, reason: "the lock screen's line");
        expect(find.text(l10n.lockForgotBodyEraseInApp), findsOneWidget, reason: 'to fix this');
        expect(find.text(l10n.lockForgotBodyErase), findsNothing, reason: '"back in"');
        await tester.tapId('lock-forgot-cancel');
        expect(find.text(l10n.lockForgotTitle), findsNothing);
        expect(bio.screenLockAsked, 0);

        bio.screenLockPass = false;
        await tester.tapId('pin-forgot');
        await tester.tapId('lock-forgot-device');
        await tester.pumpAndSettle();
        expect(bio.screenLockAsked, 1);
        expect(find.text(l10n.lockChangeCurrent), findsOneWidget, reason: 'still the current PIN');
        expect(byId('pin-forgot'), findsOneWidget);
        expect(s.lock.enabled, isTrue);
        expect(s.lock.mayResetPin, isFalse, reason: "never the lock screen's step");
        expect(store.values[_hashKey], _damaged, reason: 'untouched');
        expect(await entryCount(tester, s.app), 1);
      });

      testWidgets('erase and start over: the same confirm and wipe as the '
          'lock screen\'s, then onboarding', (tester) async {
        final store = MemorySecretStore();
        // No screen lock: erase is the only way.
        final bio = FakeBiometrics()
          ..has = false
          ..screenLock = false;
        final s = await onMeLock(tester, store: store, bio: bio);
        await open(tester);
        store.values[_hashKey] = _damaged;
        await typePin(tester, '2468');
        await tester.tapId('pin-forgot');
        expect(byId('lock-forgot-erase'), findsOneWidget, reason: 'the dialog is up');
        expect(byId('lock-forgot-device'), findsNothing);
        expect(find.text(l10n.lockForgotBodyEraseOnlyInApp), findsOneWidget, reason: 'to fix this');
        expect(find.text(l10n.lockForgotBodyEraseOnly), findsNothing, reason: '"back in"');
        await tester.tapId('lock-forgot-erase');
        expect(find.text(l10n.lockEraseBody), findsOneWidget);
        // A plain tap: past a moment the wipe's spinner turns, so it never settles.
        await tester.tap(byId('lock-erase-confirm'));
        await tester.pump();
        await waitFor(tester, byId('onb-welcome'));
        expect(find.text('Not everything was erased'), findsNothing);
        expect(s.lock.enabled, isFalse);
        expect(store.values, isEmpty);
        expect(await tester.runAsync(s.app.journal.isBlank), isTrue);
        tester.expectScreen('onb-welcome');
        expect(byId('lock-screen'), findsNothing);
      });

      testWidgets('an erase that fails: "Not everything was erased" in '
          'reach, no lock screen; the lock and the PIN stay', (tester) async {
        final store = MemorySecretStore();
        final bio = FakeBiometrics()
          ..has = false
          ..screenLock = false;
        final s = await onMeLock(tester, store: store, bio: bio);
        await open(tester);
        store.values[_hashKey] = _damaged;
        await typePin(tester, '2468');
        await tester.tapId('pin-forgot');
        await tester.tapId('lock-forgot-erase');
        // A journal that can't be wiped: its store is closed.
        await tester.runAsync(s.app.journal.close);
        // A plain tap: past a moment the wipe's spinner turns, so it never settles.
        await tester.tap(byId('lock-erase-confirm'));
        await tester.pump();
        await waitFor(tester, find.text('Not everything was erased'));

        expect(find.text('Not everything was erased'), findsOneWidget);
        expect(byId('lock-erase-retry').hitTestable(), findsOneWidget, reason: 'in reach');
        expect(byId('lock-screen'), findsNothing, reason: 'the app is open');
        expect(s.lock.erasing, isFalse);
        expect(s.lock.enabled, isTrue, reason: 'decision 67: the journal first');
        expect(store.values[_hashKey], _damaged);

        // A plain tap: past a moment the wipe's spinner turns, so it never settles.
        await tester.tap(byId('lock-erase-retry'));
        await tester.pump();
        // The last dialog's gone first, or waitFor finds it on its way out.
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Not everything was erased'), findsNothing);
        await waitFor(tester, find.text('Not everything was erased'));
        expect(find.text('Not everything was erased'), findsOneWidget);
        expect(byId('lock-screen'), findsNothing);
        await tester.tapId('lock-erase-failed-ok');
        expect(find.text('Not everything was erased'), findsNothing);

        expect(find.text(l10n.lockChangeCurrent), findsOneWidget, reason: 'the step is back');
        expect(byId('pin-forgot').hitTestable(), findsOneWidget);
        expect(byId('lock-screen'), findsNothing);
        expect(s.lock.erasing, isFalse);
        expect(s.lock.enabled, isTrue);
        expect(store.values[_hashKey], _damaged, reason: 'untouched');
      });
    });
  }

  testWidgets('Change PIN: the phone\'s screen lock, then a new PIN twice; '
      'the new PIN opens, nothing else lost', (tester) async {
    final store = MemorySecretStore();
    final bio = FakeBiometrics()..has = false;
    final s = await onMeLock(tester, store: store, bio: bio);
    await pages['Change PIN']!(tester);
    store.values[_hashKey] = _damaged;
    await typePin(tester, '2468');
    await tester.tapId('pin-forgot');
    await tester.tapId('lock-forgot-device');
    await tester.pumpAndSettle();
    expect(bio.screenLockAsked, 1);
    expect(find.text(l10n.lockSetPin), findsOneWidget, reason: 'the new PIN next');
    expect(s.lock.mayResetPin, isFalse, reason: "never the lock screen's step");
    await typePin(tester, '1357');
    expect(find.text(l10n.lockConfirmPin), findsOneWidget);
    await typePin(tester, '1357');

    tester.expectScreen('me-lock-screen');
    expect(find.text(l10n.lockPinChanged), findsOneWidget);
    expect(byId('lock-screen'), findsNothing, reason: 'not locked');
    expect(s.lock.enabled, isTrue);
    expect(s.lock.pinDamaged, isFalse);
    expect(store.values[_hashKey], startsWith('v3:4:'), reason: 'readable again');
    expect(await entryCount(tester, s.app), 1, reason: 'no data lost');

    s.lock.lockNow();
    expect(await tester.runAsync(() => s.lock.unlockWithPin('1357')), isTrue);
  });

  testWidgets('Turn off app lock: the phone\'s screen lock, then "App lock '
      'is off.", nothing else lost', (tester) async {
    final store = MemorySecretStore();
    final bio = FakeBiometrics()..has = false;
    final s = await onMeLock(tester, store: store, bio: bio);
    await pages['Turn off app lock']!(tester);
    store.values[_hashKey] = _damaged;
    await typePin(tester, '2468');
    await tester.tapId('pin-forgot');
    await tester.tapId('lock-forgot-device');
    await waitFor(tester, find.text(l10n.lockOffDone));

    expect(bio.screenLockAsked, 1);
    tester.expectScreen('me-lock-screen');
    expect(find.text(l10n.lockOffDone), findsOneWidget);
    expect(s.lock.enabled, isFalse);
    expect(s.lock.pinDamaged, isFalse);
    expect(store.values[_hashKey], isNull);
    expect(await entryCount(tester, s.app), 1, reason: 'no data lost');
  });

  group('AppLock.pinDamaged', () {
    Future<AppLock> damaged(MemorySecretStore store) async {
      final lock = AppLock(
        store: store,
        biometrics: FakeBiometrics(),
        firstRun: MemoryFirstRunMarker(),
        iterations: 50,
      );
      await lock.setPin('2468');
      store.values[_hashKey] = _damaged;
      expect(await lock.checkPin('2468'), isFalse);
      expect(lock.pinDamaged, isTrue);
      return lock;
    }

    test('only for a value this app can\'t read', () async {
      final store = _BlipStore();
      final lock = AppLock(
        store: store,
        biometrics: FakeBiometrics(),
        firstRun: MemoryFirstRunMarker(),
        iterations: 50,
      );
      await lock.setPin('2468');
      expect(await lock.checkPin('1111'), isFalse);
      expect(lock.pinDamaged, isFalse, reason: 'wrong');
      store.closed = true;
      expect(await lock.checkPin('2468'), isFalse);
      expect(lock.couldNotCheck, isTrue);
      expect(lock.pinDamaged, isFalse, reason: 'closed a moment');
      store
        ..closed = false
        ..countFails = true;
      expect(await lock.checkPin('1111'), isFalse);
      expect(lock.couldNotCheck, isTrue);
      expect(lock.pinDamaged, isFalse, reason: 'the count not kept');
    });

    test('cleared by a PIN that reads again, a new PIN, or the lock off', () async {
      var store = MemorySecretStore();
      var lock = await damaged(store);
      await lock.setPin('1357');
      expect(lock.pinDamaged, isFalse, reason: 'a new PIN');

      store = MemorySecretStore();
      lock = await damaged(store);
      await lock.clear();
      expect(lock.pinDamaged, isFalse, reason: 'off');

      // Readable again (a newer version's value, back to one this app reads).
      final readable = MemorySecretStore();
      final other = AppLock(
        store: readable,
        biometrics: FakeBiometrics(),
        firstRun: MemoryFirstRunMarker(),
        iterations: 50,
      );
      await other.setPin('2468');
      final good = readable.values[_hashKey]!;
      store = MemorySecretStore();
      lock = await damaged(store);
      store.values[_hashKey] = good;
      expect(await lock.checkPin('1111'), isFalse);
      expect(lock.pinDamaged, isFalse, reason: 'reads again');
    });

    test('checkScreenLock: never unlocks, never the new-PIN step', () async {
      final bio = FakeBiometrics();
      final lock = AppLock(
        store: MemorySecretStore(),
        biometrics: bio,
        firstRun: MemoryFirstRunMarker(),
        iterations: 50,
      );
      await lock.setPin('2468');
      lock.lockNow();
      expect(await lock.checkScreenLock('why'), isTrue);
      expect(bio.screenLockAsked, 1);
      expect(lock.locked, isTrue);
      expect(lock.mayResetPin, isFalse);
    });
  });
}
