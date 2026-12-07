// Feature 21, the backup file's two flows without their screens
// (backup_screens.dart): back up (the journal sealed into a file, handed to
// the share sheet alone) and restore (a file read and checked whole, then
// the journal replaced in one go and the settings that travel applied).
//
// On Android the key comes from the phone itself (nativePbkdf2:
// PBKDF2-HMAC-SHA256 on the platform's own thread), asked for from this
// isolate; sealing and opening then run in Dart off the UI's isolate with
// that key, and the screen keeps moving meanwhile. A version 1 file
// (Argon2id) is still opened in Dart there. On iPhone (BACKUP_CRYPTO=native)
// the phone does all of the cryptography (backup_native.dart), and Dart's
// own is never built in.

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../pig/pig_outfit.dart';
import '../core/app_config.dart' show kBackupCryptoNative;
import '../core/services.dart';
import '../data/models.dart' show ReminderTime;
import '../journal/journal_store.dart';
import '../pig/pig_name.dart' show normalizePigName;
import '../session/app_session.dart';
import '../theme/palettes.dart';
import 'backup_file.dart';
import 'backup_native.dart';
import 'backup_snapshot.dart';

/// The shortest password a new backup takes, in characters of its NFC text:
/// length only, no rules about what it holds, pasting allowed (NIST
/// 800-63B). Opening an older backup made with 8 or 9 still works: only
/// making one checks this.
const backupMinPassword = 10;

/// piggybow-backup-2026-11-28.piggybow, on the phone's own day.
String backupFileName(DateTime localToday) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'piggybow-backup-${localToday.year.toString().padLeft(4, '0')}-'
      '${two(localToday.month)}-${two(localToday.day)}.piggybow';
}

/// What the backup flows reach outside the app: the crypto, the file picker,
/// the share sheet and the cache folder. Tests swap them ([current]).
class BackupHooks {
  const BackupHooks({
    this.seal = kBackupCryptoNative ? sealNative : _sealInIsolate,
    this.open = kBackupCryptoNative ? openNative : _openInIsolate,
    this.pickFile = pickBackupFile,
    this.share = _shareSheet,
    this.cache = getTemporaryDirectory,
    this.photosMaxBytes = backupPhotosMaxBytes,
  });

  static BackupHooks _current = const BackupHooks();

  /// What the screens use.
  static BackupHooks get current => _current;

  /// A test's own; it puts the default back after.
  @visibleForTesting
  static set current(BackupHooks hooks) => _current = hooks;

  /// [data] sealed with the password into the file at the path, written a
  /// piece at a time.
  final Future<void> Function(Object? data, String password, String path)
  seal;

  /// The backup file at the path, opened with the password.
  final Future<Object?> Function(String path, String password) open;

  /// The file the person picks: its name and where its copy is, until
  /// [discardPicked]; or null if they picked none. [NotABackup] for one too
  /// large to be a backup.
  final Future<PickedBackup?> Function() pickFile;

  /// Whether the file went somewhere: false when the sheet was dismissed.
  final Future<bool> Function(XFile file) share;
  final Future<Directory> Function() cache;

  /// The receipt photos' share of the file (feature 43).
  final int photosMaxBytes;
}

/// A backup file picked to restore: its name, and its copy in the app's
/// cache (MainActivity's), read from there and deleted after.
typedef PickedBackup = ({String name, String path});

/// A backup made: whether the file went somewhere (false when the share
/// sheet was dismissed), and how many receipt photos didn't fit in it.
typedef BackupMade = ({bool shared, int photosLeftOut});

Future<void> _sealInIsolate(Object? data, String password, String path) =>
    sealBackupNow(data, password, path);

Future<Object?> _openInIsolate(String path, String password) =>
    openBackupNow(path, password);

// The iPhone's: the phone's own AES-GCM and PBKDF2 (backup_native.dart).
// Visible to tests, which reach them through a stand-in on the same channel:
// a failure here is the backup's, never a turn to Dart's own encryption.
@visibleForTesting
Future<void> sealNative(Object? data, String password, String path) =>
    sealBackupNative(
      data,
      password,
      path,
      channel: const MethodChannel(backupChannel),
    );

@visibleForTesting
Future<Object?> openNative(String path, String password) =>
    openBackupNative(path, password, channel: const MethodChannel(backupChannel));

/// [data] sealed as version 2 into the file at [path]: a fresh salt and
/// nonce, the key from [pbkdf2] (the phone's) on this isolate, then an
/// isolate that reads each photo's file itself (BackupJpeg) and writes the
/// sealed file; only the paths and the key cross into it. No key, no file:
/// a failed [pbkdf2] fails the backup, with nothing made in Dart instead.
@visibleForTesting
Future<void> sealBackupNow(
  Object? data,
  String password,
  String path, {
  Pbkdf2 pbkdf2 = nativePbkdf2,
}) async {
  final (:salt, :nonce) = newBackupSaltAndNonce();
  final key = await pbkdf2(
    backupPasswordBytes(password),
    salt,
    pbkdf2Iterations,
  );
  await Isolate.run(
    () => sealBackupV2ToFile(path, data, key: key, salt: salt, nonce: nonce),
  );
}

/// The backup file at [path] opened with [password]: its header read and
/// checked first (in an isolate), then, for version 2, the key from
/// [pbkdf2] for the file's own salt and rounds on this isolate. The isolate
/// that opens it also turns each photo's base64 into its bytes, one at a
/// time, so a photo's string can go as its bytes come; they cross back
/// uncopied.
@visibleForTesting
Future<Object?> openBackupNow(
  String path,
  String password, {
  Pbkdf2 pbkdf2 = nativePbkdf2,
}) async {
  final params = await Isolate.run(() => peekBackupParams(path));
  List<int>? key;
  if (params.version >= 2) {
    final bytes = backupPasswordBytes(password);
    // Longer than any version 2 file's password can be: not this one's.
    if (bytes.isEmpty || bytes.length > backupPasswordMaxBytes) {
      throw const BackupWontOpen();
    }
    key = await pbkdf2(bytes, params.salt, params.rounds!);
  }
  return Isolate.run(
    () async => decodeBackupPhotos(
      await openBackupFile(path, password, v2Key: key),
    ),
  );
}

/// MainActivity's document picker and the phone's PBKDF2, by these names (a
/// test checks both sides).
const backupChannel = 'com.burrowsoft.piggybow/backup';
const openBackupFileMethod = 'openBackupFile';
const pbkdf2Method = 'pbkdf2Sha256';

/// Version 2's KDF on the phone itself: PBKDF2-HMAC-SHA256 of [password]
/// (the bytes backupPasswordBytes gives) and [salt], [iterations] rounds,
/// made on the platform's own thread (PiggybowActivity.kt on Android) and
/// 32 bytes back. Its bounds are checked here before the call, and there
/// again. Any failure is thrown as it comes: there is no Dart fallback.
Future<List<int>> nativePbkdf2(
  List<int> password,
  List<int> salt,
  int iterations, {
  MethodChannel channel = const MethodChannel(backupChannel),
}) async {
  if (password.isEmpty ||
      password.length > backupPasswordMaxBytes ||
      !backupSaltWithinBounds(salt.length) ||
      !pbkdf2RoundsWithinBounds(iterations)) {
    throw ArgumentError('outside the bounds of a version 2 key');
  }
  final key = await channel.invokeMethod<Uint8List>(pbkdf2Method, {
    'password': Uint8List.fromList(password),
    'salt': Uint8List.fromList(salt),
    'iterations': iterations,
  });
  if (key == null || key.length != 32) {
    throw StateError('the phone gave no 32-byte key');
  }
  return key;
}

/// The phone's own document picker (MainActivity): no storage permission,
/// any file (a .piggybow file has no registered type). It checks the file's
/// size first and copies at most [backupMaxBytes] + 1 bytes of it, 64 KB at
/// a time, into the app's own cache, so a big video never fills the memory,
/// and it stops as soon as the first bytes aren't [backupHeaderPrefix]. The
/// copy is checked again here, read through as UTF-8 a slice at a time.
/// Null when nothing was picked; [NotABackup] for a file too large,
/// unreadable, not starting like a backup, or not text, its copy deleted.
Future<PickedBackup?> pickBackupFile({
  MethodChannel channel = const MethodChannel(backupChannel),
}) async {
  final picked = await channel.invokeMapMethod<String, Object?>(
    openBackupFileMethod,
    {'maxBytes': backupMaxBytes, 'starts': backupHeaderPrefix},
  );
  if (picked == null) return null;
  final path = picked['path'];
  if (path is! String) throw const NotABackup();
  var text = false;
  try {
    text = await _isBackupText(File(path));
  } on FileSystemException {
    // Unreadable.
  }
  if (!text) {
    await discardPicked(path);
    throw const NotABackup();
  }
  final name = picked['name'];
  return (name: name is String ? name : '', path: path);
}

/// Deletes a picked file's copy ([PickedBackup.path]): once it's restored,
/// when another is picked, and when the screen closes. What's left is swept
/// at the next start (me_actions.dart).
Future<void> discardPicked(String path) async {
  try {
    final file = File(path);
    if (await file.exists()) await file.delete();
  } on FileSystemException {
    // The next start's sweep takes it.
  }
}

final _backupHeaderBytes = utf8.encode(backupHeaderPrefix);

/// Whether [file] is at most [backupMaxBytes], begins as a backup file does
/// ([backupHeaderPrefix], compared as bytes before anything is decoded) and
/// is UTF-8 throughout, read a slice at a time.
Future<bool> _isBackupText(File file) async {
  if (await file.length() > backupMaxBytes) return false;
  final head = <int>[];
  final text = const Utf8Decoder().startChunkedConversion(_Discard());
  try {
    await for (final chunk in file.openRead()) {
      final wanted = _backupHeaderBytes.length - head.length;
      if (wanted > 0) head.addAll(chunk.take(wanted));
      text.add(chunk);
    }
    text.close();
  } on FormatException {
    return false;
  }
  if (head.length < _backupHeaderBytes.length) return false;
  for (var i = 0; i < _backupHeaderBytes.length; i++) {
    if (head[i] != _backupHeaderBytes[i]) return false;
  }
  return true;
}

/// Text read only to check it's UTF-8.
class _Discard implements Sink<String> {
  @override
  void add(String data) {}

  @override
  void close() {}
}

Future<bool> _shareSheet(XFile file) async {
  final result = await SharePlus.instance.share(ShareParams(files: [file]));
  return result.status != ShareResultStatus.dismissed;
}

/// Me → Back up to a file: the journal, the receipt photos that fit (with
/// how many didn't) and the settings that travel, sealed
/// with [password], as piggybow-backup-YYYY-MM-DD.piggybow through the share
/// sheet with nothing else in the share. The file is deleted once the sheet
/// returns (and swept at each start, with the CSV's: me_actions.dart).
/// Not shared when the sheet was dismissed: nothing went anywhere.
Future<BackupMade> backUpToFile(
  AppServices services,
  AppSession session,
  String password, {
  BackupHooks? hooks,
}) async {
  final use = hooks ?? BackupHooks.current;
  final account = session.accountState;
  // The receipt photos that fit, newest first (feature 43).
  final made = await services.journal.photosForBackup(
    await services.journal.snapshot(),
    maxBytes: use.photosMaxBytes,
  );
  final backup = BackupSnapshot(
    journal: made.journal,
    photoFiles: made.photos,
    prefs: PrefsSnapshot.take(
      session.prefs,
      reminderOn: account?.reminderOn ?? false,
      reminderTime: account?.reminderTime ?? ReminderTime.defaultTime,
    ),
  );
  final root = await use.cache();
  final folder = Directory('${root.path}/export');
  await folder.create(recursive: true);
  final file = File(
    '${folder.path}/${backupFileName(services.localDay.today)}',
  );
  try {
    // Written a piece at a time, each photo read from its file as it's
    // reached: the file's whole text is never in memory.
    await use.seal(backup.toJson(), password, file.path);
    final shared = await use.share(
      XFile(file.path, mimeType: 'application/octet-stream'),
    );
    return (shared: shared, photosLeftOut: made.leftOut);
  } finally {
    if (await file.exists()) await file.delete();
  }
}

/// The backup file at [path] (a picked one's copy), opened with [password]
/// and checked whole: what a restore would write, before anything is
/// touched. A [BackupException]
/// otherwise: [BackupWontOpen], [NotABackup] (content the journal would
/// refuse included) or [BackupTooNew].
Future<BackupSnapshot> readBackup(
  String path,
  String password, {
  BackupHooks? hooks,
}) async {
  final use = hooks ?? BackupHooks.current;
  final backup = BackupSnapshot.fromJson(await use.open(path, password));
  try {
    return BackupSnapshot(
      journal: JournalStore.checkSnapshot(backup.journal),
      prefs: backup.prefs,
    );
  } on FormatException {
    throw const NotABackup();
  }
}

/// Replaces the journal with [backup]'s (one transaction: all of it or none)
/// and applies the settings that travel: a known appearance and theme, the
/// pig's name when the file has one, and the reminder's time, with the
/// reminder off. The language stays this phone's (decision 97: the app
/// follows the phone, so a file's language is never applied). The app lock
/// stays as it is. Onboarding is the screen's to settle.
Future<void> restoreBackup(
  AppServices services,
  AppSession session,
  BackupSnapshot backup,
) async {
  await services.journal.replaceWith(backup.journal);
  final prefs = backup.prefs;

  // The rest is the person's setup, not their journal: a step that fails
  // keeps this phone's setting and never undoes the restore.
  Future<void> step(Future<void> Function() run) async {
    try {
      await run();
    } on Object {
      // Kept as it was on this phone.
    }
  }

  final mode = switch (prefs.appearance) {
    'system' => ThemeMode.system,
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => null,
  };
  if (mode != null) await step(() => session.setThemeMode(mode));
  // The chosen theme, by its name (#51): a known one only. It shows only
  // while Plus is active here, as any theme does.
  final palette = paletteByName(prefs.palette);
  if (palette != null) await step(() => session.setPalette(palette));
  // The pig's outfit (schema 8): a known one only; it shows only while Plus
  // is active here.
  final outfit = PigOutfit.fromId(prefs.outfit);
  if (outfit != null) await step(() => session.setOutfit(outfit));
  // The pig's name (schema 2): a file with none keeps this phone's.
  final pigName = normalizePigName(prefs.pigName);
  if (pigName != null) await step(() => session.setPigName(pigName));
  final reminder = prefs.restoredReminder;
  await step(
    () => session.updateReminder(on: reminder.on, time: reminder.time),
  );
}
