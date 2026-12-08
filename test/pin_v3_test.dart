import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_lock.dart';

import 'app_lock_test.dart' show FakeBiometrics;
import 'helpers.dart' show v2PinValue;

/// A read of the PIN's key held from [holdNextHashRead] until [release]:
/// the v3 rewrite caught between its check and its write.
class HeldReadStore extends MemorySecretStore {
  Completer<void>? _gate;
  var _armed = false;

  /// The gate is made here, so a [release] before the read lets it through.
  void holdNextHashRead() {
    _armed = true;
    _gate = Completer<void>();
  }

  void release() => _gate?.complete();

  @override
  Future<String?> read(String key) async {
    if (key == 'app_lock.pin_hash' && _armed) {
      _armed = false;
      await _gate!.future;
    }
    return super.read(key);
  }
}

/// A write of the PIN's key throws (a full or failing keystore), once armed.
class FailingHashStore extends MemorySecretStore {
  var fail = false;
  var hashWrites = 0;

  @override
  Future<void> write(String key, String value) async {
    if (key == 'app_lock.pin_hash') {
      hashWrites++;
      if (fail) throw StateError('write failed');
    }
    await super.write(key, value);
  }
}

/// The PIN's key can't be read just now (a locked iPhone), once armed.
class ClosedStore extends MemorySecretStore {
  var closed = false;

  @override
  Future<String?> read(String key) async {
    if (closed && key == 'app_lock.pin_hash') throw SecretUnavailable(key);
    return super.read(key);
  }
}

/// F-PIN-AUTOSUBMIT's stored PIN (the Reviewer's read list, a–d): v3 holds
/// the PIN's length with the same salt, rounds and hash as v2; v1 and v2
/// still open and become v3 after their first right PIN, through the one
/// write queue, only if nothing changed the PIN meanwhile; a value the app
/// can't read is "couldn't check", never a crash, never open.
void main() {
  const pin = 'app_lock.pin_hash';
  var now = DateTime.utc(2026, 12, 8, 9);
  late MemorySecretStore store;

  AppLock make([SecretStore? s]) => AppLock(
    store: s ?? store,
    biometrics: FakeBiometrics(),
    now: () => now,
    iterations: 50,
  );

  /// A lock whose store holds [value], read as at a start.
  Future<AppLock> loaded(String value, [MemorySecretStore? s]) async {
    final st = s ?? store;
    st.values[pin] = value;
    final lock = make(st);
    await lock.load();
    return lock;
  }

  setUp(() {
    now = DateTime.utc(2026, 12, 8, 9);
    store = MemorySecretStore();
  });

  group('constantTimeEquals (decoded hash bytes)', () {
    test('equal, first byte, last byte, other lengths', () {
      final a = List<int>.generate(32, (i) => i);
      expect(constantTimeEquals(a, List.of(a)), isTrue);
      expect(constantTimeEquals(a, List.of(a)..[0] = 99), isFalse);
      expect(constantTimeEquals(a, List.of(a)..[31] = 99), isFalse);
      expect(constantTimeEquals(a, a.sublist(0, 31)), isFalse);
      expect(constantTimeEquals(a.sublist(0, 31), a), isFalse);
      expect(constantTimeEquals(const [], const []), isTrue);
    });
  });

  group('v3', () {
    for (final p in ['2468', '13579', '864213']) {
      test('setPin stores v3 with the length (${p.length}), the same salt '
          'and hash sizes as v2', () async {
        final lock = make();
        await lock.setPin(p);
        final v = store.values[pin]!;
        expect(v, startsWith('v3:${p.length}:'));
        final parts = v.split(':');
        expect(parts, hasLength(4));
        expect(base64Decode(parts[2]), hasLength(16), reason: 'the salt');
        expect(base64Decode(parts[3]), hasLength(32), reason: 'the hash');
        expect(v, isNot(contains(p)));
        expect(lock.pinLength, p.length);
        final again = make();
        await again.load();
        expect(again.pinLength, p.length, reason: 'read at a start');
        expect(await again.unlockWithPin(p), isTrue);
      });
    }

    test('clear() and eraseAll() forget the length', () async {
      final lock = make();
      await lock.setPin('2468');
      await lock.clear();
      expect(lock.pinLength, isNull);
      await lock.setPin('13579');
      await lock.eraseAll();
      expect(lock.pinLength, isNull);
    });

    test('a length that isn\'t the typed PIN\'s is a plain wrong try', () async {
      // The hash of 2468, with 5 in front.
      final v2 = v2PinValue('2468').substring('v2:'.length);
      final lock = await loaded('v3:5:$v2');
      expect(lock.pinLength, 5);
      expect(await lock.unlockWithPin('2468'), isFalse);
      expect(lock.couldNotCheck, isFalse, reason: 'wrong, not unreadable');
      expect(jsonDecode(store.values['app_lock.fails']!)['count'], 1);
      expect(store.values[pin], 'v3:5:$v2', reason: 'never rewritten');
    });

    test('one try counts one, the same as v2: 5 wrong start the wait',
        () async {
      final lock = make();
      await lock.setPin('2468');
      for (var i = 0; i < 4; i++) {
        expect(await lock.unlockWithPin('1111'), isFalse);
        expect(lock.waitRemaining, isNull);
      }
      expect(await lock.unlockWithPin('1111'), isFalse);
      expect(lock.waitRemaining, AppLock.firstWait);
      expect(await lock.unlockWithPin('2468'), isFalse, reason: 'waiting');
    });
  });

  group('v1 and v2 become v3 after their first right PIN', () {
    test('v2: opens with 6 dots (no length), then v3 with the same salt '
        'and hash', () async {
      final v2 = v2PinValue('2468');
      final lock = await loaded(v2);
      expect(lock.locked, isTrue);
      expect(lock.pinLength, isNull, reason: 'v2 says no length');
      expect(await lock.unlockWithPin('2468'), isTrue);
      await lock.writesDone;
      expect(store.values[pin], 'v3:4:${v2.substring('v2:'.length)}');
      expect(lock.pinLength, 4);
      final again = make();
      await again.load();
      expect(await again.unlockWithPin('2468'), isTrue);
    });

    test('v1 (the salt in its own key): opens, then v3, the old key gone',
        () async {
      final salt = List<int>.generate(16, (i) => 40 + i);
      final hash = base64Encode(pbkdf2(utf8.encode('97531'), salt, 50));
      store.values['app_lock.pin_salt'] = base64Encode(salt);
      final lock = await loaded(hash);
      expect(lock.pinLength, isNull);
      expect(await lock.unlockWithPin('97531'), isTrue);
      await lock.writesDone;
      expect(store.values[pin], 'v3:5:${base64Encode(salt)}:$hash');
      expect(store.values['app_lock.pin_salt'], isNull);
      expect(lock.pinLength, 5);
    });

    test('Change PIN\'s check (checkPin) migrates too', () async {
      final lock = await loaded(v2PinValue('2468'));
      expect(await lock.checkPin('2468'), isTrue);
      await lock.writesDone;
      expect(store.values[pin], startsWith('v3:4:'));
      expect(lock.pinLength, 4);
    });

    test('never on a wrong PIN', () async {
      final v2 = v2PinValue('2468');
      final lock = await loaded(v2);
      expect(await lock.unlockWithPin('1111'), isFalse);
      await lock.writesDone;
      expect(store.values[pin], v2);
      expect(lock.pinLength, isNull);
    });

    test('never during the wait, even with the right PIN', () async {
      final v2 = v2PinValue('2468');
      final lock = await loaded(v2);
      for (var i = 0; i < AppLock.maxTries; i++) {
        await lock.unlockWithPin('1111');
      }
      expect(lock.waitRemaining, isNotNull);
      expect(await lock.unlockWithPin('2468'), isFalse);
      await lock.writesDone;
      expect(store.values[pin], v2);
    });

    test('never on "couldn\'t check"', () async {
      final closed = ClosedStore();
      final v2 = v2PinValue('2468');
      final lock = await loaded(v2, closed);
      closed.closed = true;
      expect(await lock.unlockWithPin('2468'), isFalse);
      expect(lock.couldNotCheck, isTrue);
      await lock.writesDone;
      closed.closed = false;
      expect(closed.values[pin], v2);
    });

    test('a write that fails: it still opens, and stays v2', () async {
      final failing = FailingHashStore();
      final v2 = v2PinValue('2468');
      final lock = await loaded(v2, failing);
      failing.fail = true;
      expect(await lock.unlockWithPin('2468'), isTrue, reason: 'opens');
      await lock.writesDone;
      expect(failing.hashWrites, 1, reason: 'tried once, one write');
      expect(failing.values[pin], v2);
      expect(lock.pinLength, isNull, reason: 'still 6 dots and OK');
      lock
        ..wentAway()
        ..cameBack();
      expect(await lock.unlockWithPin('2468'), isTrue, reason: 'still opens');
    });

    test('one write: the PIN\'s key written once, nothing else of it',
        () async {
      final counting = FailingHashStore();
      final lock = await loaded(v2PinValue('2468'), counting);
      await lock.unlockWithPin('2468');
      await lock.writesDone;
      expect(counting.hashWrites, 1);
    });

    test('the wrong tries and the wait: only the usual reset on a right PIN',
        () async {
      final lock = await loaded(v2PinValue('2468'));
      await lock.unlockWithPin('1111');
      await lock.unlockWithPin('1111');
      expect(jsonDecode(store.values['app_lock.fails']!)['count'], 2);
      await lock.unlockWithPin('2468');
      await lock.writesDone;
      expect(jsonDecode(store.values['app_lock.fails']!)['count'], 0);
      expect(lock.waitRemaining, isNull);
    });
  });

  group('race: the rewrite against clear() and setPin', () {
    test('the stored value changed before the rewrite reads it: left alone',
        () async {
      final held = HeldReadStore();
      final lock = await loaded(v2PinValue('2468'), held);
      // Hold the rewrite's read: the check's own has already started.
      final opening = lock.unlockWithPin('2468');
      held.holdNextHashRead();
      expect(await opening, isTrue);
      // Another writer got there first (a PIN changed elsewhere).
      held.values[pin] = 'changed';
      held.release();
      await lock.writesDone;
      expect(held.values[pin], 'changed', reason: 'compare-and-set');
      expect(lock.pinLength, isNull);
    });

    test('clear() while the rewrite is pending: the store stays empty and '
        'the lock off', () async {
      final held = HeldReadStore();
      final lock = await loaded(v2PinValue('2468'), held);
      final opening = lock.unlockWithPin('2468');
      held.holdNextHashRead();
      expect(await opening, isTrue);
      final clearing = lock.clear();
      held.release();
      await clearing;
      await lock.writesDone;
      expect(held.values[pin], isNull);
      expect(held.values, isEmpty);
      expect(lock.enabled, isFalse);
      expect(lock.pinLength, isNull);
    });

    test('setPin while the rewrite is pending: the new PIN stands', () async {
      final held = HeldReadStore();
      final lock = await loaded(v2PinValue('2468'), held);
      final opening = lock.unlockWithPin('2468');
      held.holdNextHashRead();
      expect(await opening, isTrue);
      final setting = lock.setPin('13579');
      held.release();
      await setting;
      await lock.writesDone;
      expect(held.values[pin], startsWith('v3:5:'));
      expect(lock.pinLength, 5);
      lock
        ..wentAway()
        ..cameBack();
      expect(await lock.unlockWithPin('2468'), isFalse, reason: 'the old one');
      expect(await lock.unlockWithPin('13579'), isTrue, reason: 'the new one');
    });
  });

  group('a stored value the app can\'t read: "couldn\'t check", never a '
      'crash, never open, never a try', () {
    final good = v2PinValue('2468').substring('v2:'.length);
    final salt = good.split(':')[0];
    final shapes = <String, String>{
      'v2 with one part': 'v2:$salt',
      'v2 with three parts': 'v2:$good:x',
      'v2, not base64': 'v2:!!!:???',
      'v2, a short hash': 'v2:$salt:${base64Encode([1, 2, 3])}',
      'v2, an empty salt': 'v2::${good.split(':')[1]}',
      'v3 with two parts': 'v3:4:$salt',
      'v3, length 7': 'v3:7:$good',
      'v3, length 3': 'v3:3:$good',
      'v3, length 04': 'v3:04:$good',
      'v3, length x': 'v3:x:$good',
      'an unknown version': 'v9:$good',
      'the hash alone, with no salt key': good.split(':')[1],
      'empty': '',
    };
    for (final MapEntry(key: name, value: value) in shapes.entries) {
      test(name, () async {
        final lock = await loaded(value);
        expect(lock.locked, isTrue, reason: 'a PIN is there: locked');
        expect(lock.pinLength, isNull, reason: '6 dots and OK');
        expect(await lock.unlockWithPin('2468'), isFalse);
        expect(lock.couldNotCheck, isTrue);
        expect(lock.locked, isTrue);
        expect(store.values['app_lock.fails'], isNull, reason: 'no try');
        await lock.writesDone;
        expect(store.values[pin], value, reason: 'never rewritten');
      });
    }
  });
}

