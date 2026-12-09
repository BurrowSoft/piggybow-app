import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lock_rules/lock_rules.dart' show LockState, lockState;

/// The app lock (plan §3.11): a 4–6 digit PIN, optional fingerprint or face,
/// "lock after" a time away. The PIN is stored only as a salted PBKDF2 hash
/// in the platform keystore (secure storage, never backed up) and never
/// leaves the phone. Off until the person turns it on in Me.
enum LockAfter {
  immediately(Duration.zero),
  oneMinute(Duration(minutes: 1)),
  fiveMinutes(Duration(minutes: 5));

  const LockAfter(this.delay);
  final Duration delay;
}

/// Where the lock keeps its secrets (Android's keystore; on an iPhone, files
/// in the app's own folder, FileSecretStore; a map in tests).
abstract interface class SecretStore {
  /// Every key, for every id (Delete everything).
  Future<void> deleteAll();

  /// [key]'s value, or null when there's none. Throws [SecretUnavailable]
  /// when there is one that can't be read now (an iPhone that's locked).
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// A secret that's there but can't be read now: an iPhone's file whose
/// Data Protection keeps it closed while the phone is locked. Never the
/// same as "none": a PIN that can't be read still locks.
class SecretUnavailable implements Exception {
  const SecretUnavailable(this.key);

  final String key;

  @override
  String toString() => 'SecretUnavailable($key)';
}

class KeystoreSecretStore implements SecretStore {
  const KeystoreSecretStore();

  /// On iOS, this iPhone's keychain only (decision 21): a restore to
  /// another phone arrives with no PIN, so the lock is off, never locked
  /// out. Android's keystore never leaves the phone, and the backup rules
  /// leave the plugin's files out (decision 72).
  @visibleForTesting
  static const storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );

  @override
  Future<String?> read(String key) => storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => storage.delete(key: key);

  @override
  Future<void> deleteAll() => storage.deleteAll();
}

class MemorySecretStore implements SecretStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<void> deleteAll() async => values.clear();
}

/// Whether this install has run the lock before. The iOS Keychain survives
/// an uninstall (and a passed-on phone), SharedPreferences doesn't: a lock
/// found without the marker belongs to an earlier install and is cleared
/// (#50 review).
abstract interface class FirstRunMarker {
  Future<bool> seen();
  Future<void> markSeen();
}

class PrefsFirstRunMarker implements FirstRunMarker {
  const PrefsFirstRunMarker();

  static const _key = 'app_lock.installed';

  @override
  Future<bool> seen() async =>
      (await SharedPreferences.getInstance()).getBool(_key) ?? false;

  @override
  Future<void> markSeen() async =>
      (await SharedPreferences.getInstance()).setBool(_key, true);
}

class MemoryFirstRunMarker implements FirstRunMarker {
  MemoryFirstRunMarker({this.wasSeen = true});

  bool wasSeen;

  @override
  Future<bool> seen() async => wasSeen;

  @override
  Future<void> markSeen() async => wasSeen = true;
}

/// What the phone's backup carries of the lock (decision 17): a plain
/// setting that says it's on. The PIN never goes with it, so a restore
/// shows as "on" with no PIN.
abstract interface class LockMirror {
  Future<bool> lockOn();
  Future<void> setLockOn(bool on);

  /// Me's App lock row says "Off after a restore" until it's opened.
  Future<bool> restoreNotice();
  Future<void> setRestoreNotice(bool pending);
}

class PrefsLockMirror implements LockMirror {
  const PrefsLockMirror();

  static const _on = 'app_lock.on';
  static const _notice = 'app_lock.restore_notice';

  @override
  Future<bool> lockOn() async =>
      (await SharedPreferences.getInstance()).getBool(_on) ?? false;

  @override
  Future<void> setLockOn(bool on) async =>
      (await SharedPreferences.getInstance()).setBool(_on, on);

  @override
  Future<bool> restoreNotice() async =>
      (await SharedPreferences.getInstance()).getBool(_notice) ?? false;

  @override
  Future<void> setRestoreNotice(bool pending) async =>
      (await SharedPreferences.getInstance()).setBool(_notice, pending);
}

class MemoryLockMirror implements LockMirror {
  MemoryLockMirror({this.on = false, this.notice = false});

  bool on;
  bool notice;

  @override
  Future<bool> lockOn() async => on;

  @override
  Future<void> setLockOn(bool on) async => this.on = on;

  @override
  Future<bool> restoreNotice() async => notice;

  @override
  Future<void> setRestoreNotice(bool pending) async => notice = pending;
}

enum BiometricKind { faceId, touchId, other }

/// Fingerprint / face, when the device has them enrolled.
abstract interface class Biometrics {
  Future<bool> available();

  /// True when the user passed; false when they cancelled or failed.
  Future<bool> authenticate(String reason);

  /// What this iPhone has set up, so the app can say Face ID or Touch ID.
  /// [BiometricKind.other] everywhere else, and on an iPhone with neither set
  /// up, where naming one could be wrong.
  Future<BiometricKind> kind();

  /// Whether the phone has a screen lock of its own (a PIN, pattern or
  /// password, or a fingerprint or face), so Forgot PIN can ask for it.
  Future<bool> screenLockSet();

  /// The phone's own screen lock, whichever kind it has (decision 19): true
  /// when the person passed, false when they cancelled or failed.
  Future<bool> authenticateWithScreenLock(String reason);
}

class DeviceBiometrics implements Biometrics {
  DeviceBiometrics();

  final _auth = LocalAuthentication();

  @override
  Future<bool> available() async {
    try {
      return await _auth.canCheckBiometrics &&
          (await _auth.getAvailableBiometrics()).isNotEmpty;
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> screenLockSet() async {
    try {
      // Android: the keyguard is secure or biometrics are enrolled; iOS: a
      // passcode is set.
      return await _auth.isDeviceSupported();
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> authenticateWithScreenLock(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          // The phone's PIN, pattern or password counts, not only a finger
          // or a face.
          biometricOnly: false,
          stickyAuth: true,
        ),
      );
    } on Object {
      return false;
    }
  }

  @override
  Future<BiometricKind> kind() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return BiometricKind.other;
    try {
      final types = await _auth.getAvailableBiometrics();
      if (types.contains(BiometricType.face)) return BiometricKind.faceId;
      if (types.contains(BiometricType.fingerprint)) {
        return BiometricKind.touchId;
      }
      return BiometricKind.other;
    } on Object {
      return BiometricKind.other;
    }
  }
}

/// PBKDF2-HMAC-SHA256 ([iterations] rounds, 32 bytes).
@visibleForTesting
List<int> pbkdf2(List<int> password, List<int> salt, int iterations) {
  final hmac = Hmac(sha256, password);
  final block = Uint8List.fromList([...salt, 0, 0, 0, 1]);
  var u = hmac.convert(block).bytes;
  final out = List<int>.from(u);
  for (var i = 1; i < iterations; i++) {
    u = hmac.convert(u).bytes;
    for (var j = 0; j < out.length; j++) {
      out[j] ^= u[j];
    }
  }
  return out;
}

/// Whether [a] and [b] hold the same bytes, in a time that depends only on
/// their lengths, never on where they first differ. Different lengths are
/// simply false.
@visibleForTesting
bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

/// The stored PIN, read: its salt and hash (base64, as stored, and
/// decoded), and its length when the value says it (v3).
@visibleForTesting
class StoredPin {
  StoredPin._(this.saltB64, this.hashB64, this.length)
    : salt = base64Decode(saltB64),
      hash = base64Decode(hashB64) {
    if (salt.isEmpty || hash.length != 32) {
      throw const FormatException('not a stored PIN');
    }
  }

  /// `v3:<length>:<salt>:<hash>` (F-PIN-AUTOSUBMIT), `v2:<salt>:<hash>`
  /// (row 19), or before row 19 the hash alone with the salt in its own key
  /// ([ownSalt]). Anything else throws [FormatException].
  factory StoredPin.parse(String stored, String? ownSalt) {
    if (stored.startsWith(AppLock._v3)) {
      final parts = stored.substring(AppLock._v3.length).split(':');
      if (parts.length != 3) throw const FormatException('not a stored PIN');
      final length = int.tryParse(parts[0]);
      if (length == null || length < 4 || length > 6 || parts[0] != '$length') {
        throw const FormatException('not a stored PIN');
      }
      return StoredPin._(parts[1], parts[2], length);
    }
    if (stored.startsWith(AppLock._v2)) {
      final parts = stored.substring(AppLock._v2.length).split(':');
      if (parts.length != 2) throw const FormatException('not a stored PIN');
      return StoredPin._(parts[0], parts[1], null);
    }
    if (ownSalt == null) throw const FormatException('not a stored PIN');
    return StoredPin._(ownSalt, stored, null);
  }

  final String saltB64;
  final String hashB64;
  final List<int> salt;
  final List<int> hash;

  /// The PIN's length (v3); null for an older value, which doesn't say.
  final int? length;
}

class AppLock extends ChangeNotifier {
  AppLock({
    required this.store,
    required this.biometrics,
    FirstRunMarker? firstRun,
    LockMirror? mirror,
    DateTime Function()? now,
    this.iterations = 60000,
  }) : firstRun = firstRun ?? MemoryFirstRunMarker(),
       mirror = mirror ?? MemoryLockMirror(),
       _now = now ?? DateTime.now;

  final SecretStore store;
  final Biometrics biometrics;
  final FirstRunMarker firstRun;

  /// "On" in the settings the phone's backup carries (decision 17).
  final LockMirror mirror;
  final DateTime Function() _now;

  /// PBKDF2 rounds (tests use fewer).
  final int iterations;

  /// The lock belongs to this phone, not to an account (decision 70): one
  /// set of keys, all in secure storage.
  static const _kHash = 'app_lock.pin_hash';

  /// The salt's own key before row 19; read for an older PIN, then removed.
  static const _kSalt = 'app_lock.pin_salt';
  static const _kSettings = 'app_lock.settings';
  static const _kFails = 'app_lock.fails';

  /// The stored PIN since row 19: `v2:<salt b64>:<hash b64>` in pin_hash.
  static const _v2 = 'v2:';

  /// Since F-PIN-AUTOSUBMIT: `v3:<length>:<salt b64>:<hash b64>`, the same
  /// salt, rounds and hash as v2 with the PIN's length in front, so the pad
  /// can check it as its last digit is typed. A v1 or v2 PIN becomes v3
  /// after the first right PIN ([_migrate]).
  static const _v3 = 'v3:';

  /// 5 wrong PINs → a 30 s wait, doubling after each further wrong one.
  static const maxTries = 5;
  static const firstWait = Duration(seconds: 30);

  bool _enabled = false;
  bool _biometricsOn = false;
  bool _mayResetPin = false;
  LockAfter _lockAfter = LockAfter.immediately;
  bool _locked = false;
  int _fails = 0;
  DateTime? _waitUntil;
  DateTime? _awaySince;

  /// A PIN being stored (the hash takes seconds on a slow phone): the lock
  /// counts as on from the moment the PIN is confirmed (row 18: leaving
  /// in that window came back unlocked).
  Future<void>? _arming;

  bool get enabled => _enabled;

  /// The stored PIN's length, for the pad to check it as its last digit is
  /// typed (F-PIN-AUTOSUBMIT); null when the stored value doesn't say (a PIN
  /// from before it, until its first right entry) or there's no PIN.
  int? get pinLength => _pinLength;
  int? _pinLength;

  /// Every write of the PIN's own key goes through here, one after the
  /// other: setPin, clear(), eraseAll() and the v3 rewrite ([_migrate]), so
  /// a rewrite that runs late can never undo a PIN changed or a lock turned
  /// off just before it.
  ///
  /// No future is kept while nothing is queued: a job then starts at once,
  /// in its caller's zone (a future made in one zone and waited on from
  /// another can wait forever: a test's fake clock against real async).
  Future<void>? _writes;

  Future<T> _serial<T>(Future<T> Function() job) {
    final before = _writes;
    final run = before == null ? Future<T>.sync(job) : before.then((_) => job());
    late final Future<void> tail;
    tail = run
        .then<void>((_) {}, onError: (Object _) {})
        .whenComplete(() {
          if (identical(_writes, tail)) _writes = null;
        });
    _writes = tail;
    return run;
  }

  /// Done when every queued write is (tests).
  @visibleForTesting
  Future<void> get writesDone => _writes ?? Future<void>.value();

  /// The last PIN check couldn't read the stored PIN, or couldn't keep its
  /// count (a locked iPhone): "try again in a moment", never
  /// a wrong attempt.
  bool get couldNotCheck => _couldNotCheck;
  bool _couldNotCheck = false;

  /// The stored PIN is there but this app can't read it (damaged, or from a
  /// newer version), as the last check found: not a blip that passes, so
  /// Change PIN and Turn off app lock offer Forgot PIN (F-PIN-CORRUPT-INAPP).
  /// A PIN that reads again, a new PIN, or the lock off clears it.
  bool get pinDamaged => _pinDamaged;
  bool _pinDamaged = false;

  /// The PIN was there at the start but couldn't be read (a locked iPhone):
  /// on and locked until it's read, when the app comes back ([cameBack]).
  bool _unreadable = false;

  /// The lock was on before a restore that brought no PIN: Me's row says
  /// so until it's opened ([dismissRestoreNotice]).
  bool get restoreNoticePending => _restoreNotice;
  bool _restoreNotice = false;

  /// On, or being turned on: what leaving the app (and the cover) must
  /// follow. [enabled] stays false until the PIN is stored.
  bool get on => _enabled || _arming != null;
  bool get biometricsOn => _biometricsOn;
  LockAfter get lockAfter => _lockAfter;

  /// Forgot PIN: the phone's own screen lock let the person in, so a new PIN
  /// may be chosen ([resetPin]). Still locked until it is. Leaving the app
  /// takes it back.
  bool get mayResetPin => _mayResetPin;

  /// The lock screen is up.
  bool get locked => on && _locked;

  /// How long until another PIN may be tried; null when it may now. Wall
  /// clock on purpose: rolling the device clock back can skip the wait, a
  /// fair trade since the PIN never leaves the phone (#50 review).
  Duration? get waitRemaining {
    final until = _waitUntil;
    if (until == null) return null;
    final left = until.difference(_now());
    return left > Duration.zero ? left : null;
  }

  /// Reads the stored state; a cold start with the lock on starts locked,
  /// so the lock is up before the first frame.
  Future<void> load() async {
    if (!await firstRun.seen()) {
      // A lock left in the keystore by an earlier install: not this one's.
      await clear();
      await firstRun.markSeen();
      return;
    }
    await _read();
  }

  /// Delete everything (plan §3.8), and Forgot PIN's erase after it: every
  /// PIN, setting and count this lock kept in secure storage. The lock is
  /// off afterwards.
  Future<void> eraseAll() async {
    await _serial(store.deleteAll);
    await _mirrorOn(false);
    _resetMemory();
    notifyListeners();
  }

  void _resetMemory() {
    _enabled = false;
    _pinLength = null;
    _biometricsOn = false;
    _mayResetPin = false;
    _pinDamaged = false;
    _lockAfter = LockAfter.immediately;
    _locked = false;
    _fails = 0;
    _waitUntil = null;
    _awaySince = null;
  }

  Future<void> _read() async {
    final String? hash, settings, fails;
    try {
      hash = await store.read(_kHash);
      settings = await store.read(_kSettings);
      fails = await store.read(_kFails);
    } on SecretUnavailable {
      // There, but closed (a locked iPhone): on and locked, never "no PIN".
      // Read again when the app comes back (cameBack).
      _unreadable = true;
      _enabled = true;
      _locked = true;
      notifyListeners();
      return;
    }
    _unreadable = false;
    final pin = hash != null;
    _enabled = pin;
    _pinLength = _lengthOf(hash);
    await _checkRestore(pin: pin);
    if (settings != null) {
      final s = jsonDecode(settings) as Map<String, dynamic>;
      _biometricsOn = s['biometrics'] == true;
      _lockAfter = LockAfter.values.firstWhere(
        (l) => l.name == s['lockAfter'],
        orElse: () => LockAfter.immediately,
      );
    }
    if (fails != null) {
      final f = jsonDecode(fails) as Map<String, dynamic>;
      _fails = f['count'] as int? ?? 0;
      final until = f['until'] as String?;
      _waitUntil = until == null ? null : DateTime.parse(until);
    }
    _locked = _enabled;
    notifyListeners();
  }

  /// A restore brings the settings but never the PIN (decision 17): "on"
  /// with no PIN is one. The lock is off, and Me says so until its row is
  /// opened. A PIN with the setting off (a write that failed) sets it
  /// again. Best effort: a PIN alone decides the lock.
  Future<void> _checkRestore({required bool pin}) async {
    try {
      final mirrored = await mirror.lockOn();
      final state = lockState(prefsLockOn: mirrored, pinExists: pin);
      if (state == LockState.offAfterRestore) {
        await mirror.setLockOn(false);
        await mirror.setRestoreNotice(true);
      } else if (pin && !mirrored) {
        await mirror.setLockOn(true);
      }
      _restoreNotice = !pin && await mirror.restoreNotice();
    } on Object {
      // The notice is a courtesy; the lock follows the PIN alone.
    }
  }

  /// "On" or "off" in the backed-up settings. Turning the lock on or off
  /// answers any restore notice. Best effort, as above.
  Future<void> _mirrorOn(bool on) async {
    _restoreNotice = false;
    try {
      await mirror.setLockOn(on);
      await mirror.setRestoreNotice(false);
    } on Object {
      // Then a restore goes unnoticed; the lock itself is unaffected.
    }
  }

  /// Me's App lock row was opened: its after-restore line has been read.
  Future<void> dismissRestoreNotice() async {
    if (!_restoreNotice) return;
    _restoreNotice = false;
    notifyListeners();
    try {
      await mirror.setRestoreNotice(false);
    } on Object {
      // At worst it shows once more at the next start.
    }
  }

  /// The length [stored] says (v3); null for anything else.
  static int? _lengthOf(String? stored) {
    if (stored == null || !stored.startsWith(_v3)) return null;
    try {
      return StoredPin.parse(stored, null).length;
    } on FormatException {
      return null;
    }
  }

  static bool validPin(String pin) => RegExp(r'^\d{4,6}$').hasMatch(pin);

  /// Off the UI isolate at the real round count (#50 review); inline for
  /// the small counts tests use.
  Future<String> _hash(String pin, List<int> salt) async =>
      base64Encode(await _hashBytes(pin, salt));

  Future<List<int>> _hashBytes(String pin, List<int> salt) async {
    final password = utf8.encode(pin);
    final rounds = iterations;
    return rounds > 1000
        ? await Isolate.run(() => pbkdf2(password, salt, rounds))
        : pbkdf2(password, salt, rounds);
  }

  /// Turns the lock on (or changes the PIN). Unlocked afterwards, unless
  /// the app left and came back while the PIN was being stored: then it's
  /// locked, and [unlockWithPin] waits for the stored PIN.
  Future<void> setPin(String pin) async {
    if (!validPin(pin)) throw ArgumentError('PIN must be 4–6 digits');
    final done = Completer<void>();
    _arming = done.future;
    _locked = false;
    try {
      final rnd = Random.secure();
      final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
      // Salt and hash in one value, one write (row 19): a new salt stored
      // before a failed hash write made the old PIN never match again.
      final hash = await _hash(pin, salt);
      await _serial(() async {
        await store.write(
          _kHash,
          '$_v3${pin.length}:${base64Encode(salt)}:$hash',
        );
        _pinLength = pin.length;
        _pinDamaged = false;
        try {
          await store.delete(_kSalt); // the pre-row-19 separate salt
        } on Object {
          // Unused from now on; a later setPin or clear() removes it.
        }
      });
      await _saveFails(0, null);
      _enabled = true;
      await _saveSettings();
      await _mirrorOn(true);
    } finally {
      _arming = null;
      done.complete();
      notifyListeners();
    }
  }

  /// Checks [pin] while locked. Wrong ones count toward the wait.
  Future<bool> unlockWithPin(String pin) async {
    final ok = await _checkPin(pin);
    if (ok) _locked = false;
    notifyListeners();
    return ok;
  }

  /// Change PIN's first step: checks [pin] without unlocking anything. Wrong
  /// ones count toward the same wait as the lock screen's, both ways.
  Future<bool> checkPin(String pin) async {
    final ok = await _checkPin(pin);
    notifyListeners();
    return ok;
  }

  Future<bool> _checkPin(String pin) async {
    _couldNotCheck = false;
    final arming = _arming;
    if (arming != null) await arming;
    if (waitRemaining != null) return false;
    final String? stored;
    final String? ownSalt;
    try {
      stored = await store.read(_kHash);
      ownSalt = stored == null || stored.startsWith(_v2) || stored.startsWith(_v3)
          ? null
          : await store.read(_kSalt);
    } on SecretUnavailable {
      // Closed just now (a locked iPhone): "try again in a moment", never
      // a wrong attempt.
      _couldNotCheck = true;
      return false;
    }
    if (stored == null) return false;
    final StoredPin saved;
    try {
      saved = StoredPin.parse(stored, ownSalt);
    } on FormatException {
      // A value this app can't read (damaged, or from a newer version):
      // never a wrong attempt, never open; the pads say it can't be read
      // ([pinDamaged]). Forgot PIN is the way out: on the lock screen, and
      // on Change PIN and Turn off app lock (F-PIN-CORRUPT-INAPP).
      _couldNotCheck = true;
      _pinDamaged = true;
      return false;
    }
    _pinDamaged = false;
    // A v3 length that isn't the typed one is a plain wrong PIN.
    final ok =
        constantTimeEquals(await _hashBytes(pin, saved.salt), saved.hash) &&
        (saved.length == null || saved.length == pin.length);
    final failsBefore = _fails;
    final waitBefore = _waitUntil;
    try {
      if (ok) {
        await _saveFails(0, null);
      } else {
        final fails = _fails + 1;
        DateTime? until;
        if (fails >= maxTries) {
          final doublings = fails - maxTries;
          until = _now().add(firstWait * (1 << doublings.clamp(0, 10)));
        }
        await _saveFails(fails, until);
      }
    } on Object {
      // The count couldn't be kept (a locked iPhone, a full disk). A right
      // PIN still opens; a wrong one isn't counted, and says "try again in
      // a moment".
      if (!ok) {
        _fails = failsBefore;
        _waitUntil = waitBefore;
        _couldNotCheck = true;
      }
    }
    if (ok && saved.length == null) {
      unawaited(_migrate(stored, saved, pin.length, ownSalt: ownSalt != null));
    }
    return ok;
  }

  /// A v1 or v2 PIN, just entered right, stored again as v3 with its length:
  /// the same salt and hash, one write, through [_serial], and only if the
  /// stored value is still the one just checked (a PIN changed or a lock
  /// turned off meanwhile stays as it is). A write that fails leaves the
  /// older value, which still opens.
  Future<void> _migrate(
    String checked,
    StoredPin saved,
    int length, {
    required bool ownSalt,
  }) => _serial(() async {
    try {
      if (await store.read(_kHash) != checked) return;
      await store.write(
        _kHash,
        '$_v3$length:${saved.saltB64}:${saved.hashB64}',
      );
    } on Object {
      return;
    }
    _pinLength = length;
    if (ownSalt) {
      try {
        await store.delete(_kSalt);
      } on Object {
        // Unused from now on; a later setPin or clear() removes it.
      }
    }
    notifyListeners();
  });

  Future<bool> unlockWithBiometrics(String reason) async {
    if (!_biometricsOn) return false;
    final ok = await biometrics.authenticate(reason);
    if (ok) {
      await _saveFails(0, null);
      _locked = false;
      notifyListeners();
    }
    return ok;
  }

  /// The fingerprint or face, checked without unlocking: for a change made
  /// while the app is open (turning the lock off). A pass clears the wrong
  /// tries, as [unlockWithBiometrics] does; [locked] is left as it is.
  Future<bool> checkBiometrics(String reason) async {
    if (!_biometricsOn) return false;
    final ok = await biometrics.authenticate(reason);
    if (ok) await _saveFails(0, null);
    return ok;
  }

  Future<void> setBiometrics({required bool on}) async {
    _biometricsOn = on;
    await _saveSettings();
    notifyListeners();
  }

  Future<void> setLockAfter(LockAfter value) async {
    _lockAfter = value;
    await _saveSettings();
    notifyListeners();
  }

  /// Forgot PIN's first path (decision 19): the phone's own screen lock. A
  /// pass lets a new PIN be chosen ([resetPin]); nothing is unlocked yet.
  Future<bool> verifyWithScreenLock(String reason) async {
    final ok = await biometrics.authenticateWithScreenLock(reason);
    _mayResetPin = ok && locked;
    notifyListeners();
    return _mayResetPin;
  }

  /// Forgot PIN inside the open app (F-PIN-CORRUPT-INAPP): the phone's own
  /// screen lock, checked without unlocking and without the lock screen's
  /// new-PIN step ([mayResetPin] stays as it is). Change PIN and Turn off
  /// app lock offer it only once the PIN couldn't be checked.
  Future<bool> checkScreenLock(String reason) =>
      biometrics.authenticateWithScreenLock(reason);

  /// Forgot PIN's erase is running: the lock screen stays up until it's
  /// done, even after the PIN is gone, so a step that still fails is said
  /// there ("Not everything was erased") and never skipped.
  bool get erasing => _erasing;
  bool _erasing = false;

  void setErasing({required bool on}) {
    if (_erasing == on) return;
    _erasing = on;
    notifyListeners();
  }

  /// Leaves the new-PIN step for the PIN pad, without a new PIN.
  void cancelResetPin() {
    if (!_mayResetPin) return;
    _mayResetPin = false;
    notifyListeners();
  }

  /// The new PIN after the phone's screen lock let the person in: stored in
  /// place of the forgotten one, the wrong tries forgotten, and unlocked.
  /// Only after [verifyWithScreenLock] passed.
  Future<void> resetPin(String pin) async {
    if (!_mayResetPin) {
      throw StateError("A new PIN only after the phone's screen lock");
    }
    await setPin(pin);
    _mayResetPin = false;
    notifyListeners();
  }

  /// Off: the PIN and settings are erased (Me → App lock off).
  Future<void> clear() async {
    // A PIN still being stored lands first, then goes: otherwise its write
    // could follow the erase and turn the lock back on (review N5).
    final arming = _arming;
    if (arming != null) await arming;
    await _serial(() async {
      for (final k in [_kHash, _kSalt, _kSettings, _kFails]) {
        await store.delete(k);
      }
    });
    await _mirrorOn(false);
    _resetMemory();
    notifyListeners();
  }

  /// Opened from the home-screen widget: the lock screen first, whatever
  /// "lock after" says (decision 174).
  void lockNow() {
    if (!on || _locked) return;
    _locked = true;
    notifyListeners();
  }

  /// The app went to the background. A new PIN not yet chosen after the
  /// phone's screen lock has to wait for it again.
  void wentAway() {
    _awaySince ??= _now();
    if (_mayResetPin) {
      _mayResetPin = false;
      notifyListeners();
    }
  }

  /// The app came back: locks when it was away at least [lockAfter]. A PIN
  /// that couldn't be read at the start is read now.
  void cameBack() {
    final since = _awaySince;
    _awaySince = null;
    if (_unreadable) unawaited(_read());
    if (!on || since == null) return;
    if (_now().difference(since) >= _lockAfter.delay) {
      _locked = true;
      notifyListeners();
    }
  }

  Future<void> _saveSettings() => store.write(
    _kSettings,
    jsonEncode({
      'biometrics': _biometricsOn,
      'lockAfter': _lockAfter.name,
    }),
  );

  Future<void> _saveFails(int count, DateTime? until) {
    _fails = count;
    _waitUntil = until;
    return store.write(
      _kFails,
      jsonEncode({'count': count, 'until': until?.toIso8601String()}),
    );
  }
}
