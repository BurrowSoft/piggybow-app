// Feature 40, the backup file on iPhone: sealed and opened by the phone's
// own cryptography (BackupCryptoCore.swift: CommonCrypto's PBKDF2-HMAC-SHA256
// and CryptoKit's AES-256-GCM), the format (header, checks, envelope, gzip)
// Dart's as on Android (backup_format.dart). Swift sees bytes, paths and
// numbers only, never JSON, so the format has one implementation.
//
// The payload crosses as files, not over the channel (a copy each way would
// be 4 to 5 times its size): each in the work folder Swift makes in the
// app's cache, backup-work, with NSFileProtectionComplete and kept out of
// device backups. Dart writes into the file Swift made (never making it
// again, so it keeps its class), every work file is deleted after, and the
// folder is swept at each start (me_actions.dart). The sealed file is
// written next to where it goes as <name>.part and renamed only once it's
// whole, so a half file is never shared.
//
// This file imports nothing of Dart's own cryptography (a test checks), and
// no iPhone build reaches the Dart path (app_config.dart's
// kBackupCryptoNative): on a missing channel these throw, and nothing falls
// back to Dart.

import 'dart:io' show File, FileSystemException;
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart' show MethodChannel, PlatformException;

import 'backup_format.dart';
import 'backup_snapshot.dart' show decodeBackupPhotos;

/// The iPhone's backup methods, on backup_flow.dart's backupChannel (a test
/// checks both sides): a new empty work file, then sealing and opening one.
const createWorkFileMethod = 'createWorkFile';
const sealFileMethod = 'sealFile';
const openFileMethod = 'openFile';

/// What Swift answers when the key doesn't open the payload, or the file
/// was changed (one error for both, as on Android), and when the payload is
/// shorter than its tag.
const wontOpenCode = 'wont-open';
const notABackupCode = 'not-a-backup';

/// [data] sealed as version 2 into the file at [path] by the phone: its
/// gzip(JSON) into a work file, sealed by Swift into another (the ciphertext,
/// then the tag), then the envelope written from that to `<path>.part`,
/// renamed to [path] once whole. Nothing at [path] and no work file left if
/// any step fails.
Future<void> sealBackupNative(
  Object? data,
  String password,
  String path, {
  required MethodChannel channel,
  RandomBytes randomBytes = backupSecureBytes,
}) async {
  final passwordBytes = backupPasswordBytes(password);
  if (!backupPasswordWithinBounds(passwordBytes)) {
    throw ArgumentError('outside the bounds of a version 2 password');
  }
  final (:salt, :nonce) = newBackupSaltAndNonce(randomBytes: randomBytes);
  final header = backupHeader((
    version: 2,
    argon2: null,
    rounds: pbkdf2Iterations,
    salt: salt,
    nonce: nonce,
  ));
  final part = '$path.part';
  final work = <String>[];
  try {
    final plain = await _workFile(channel, work);
    final box = await _workFile(channel, work);
    await Isolate.run(() => writeGzipJsonToFile(data, plain));
    await _call(channel, sealFileMethod, {
      'password': Uint8List.fromList(passwordBytes),
      'salt': salt,
      'iterations': pbkdf2Iterations,
      'nonce': nonce,
      'aad': backupAad(header),
      'inPath': plain,
      'outPath': box,
    });
    await Isolate.run(() => writeSealedFileFrom(header, box, part));
    File(part).renameSync(path);
  } on Object {
    _delete(part);
    rethrow;
  } finally {
    work.forEach(_delete);
  }
}

/// The backup file at [path] opened with [password] by the phone: its header
/// checked first (a version 1 file is [BackupOlderVersion]: its Argon2id
/// would be Dart's own encryption), its payload decoded into a work file,
/// opened by Swift into another, then gunzipped and decoded (each photo's
/// base64 turned into its bytes) off the UI's isolate. No work file left.
Future<Object?> openBackupNative(
  String path,
  String password, {
  required MethodChannel channel,
}) async {
  final params = await Isolate.run(() => peekBackupParams(path));
  if (params.version == 1) throw const BackupOlderVersion();
  final passwordBytes = backupPasswordBytes(password);
  // Longer than any version 2 file's password can be: not this one's.
  if (!backupPasswordWithinBounds(passwordBytes)) {
    throw const BackupWontOpen();
  }
  final work = <String>[];
  try {
    final box = await _workFile(channel, work);
    final plain = await _workFile(channel, work);
    final read = await Isolate.run(() => writeBackupPayloadToFile(path, box));
    // The file read twice: what's opened is what was checked.
    if (read.version != 2 ||
        read.rounds != params.rounds ||
        !_same(read.salt, params.salt) ||
        !_same(read.nonce, params.nonce)) {
      throw const NotABackup();
    }
    await _call(channel, openFileMethod, {
      'password': Uint8List.fromList(passwordBytes),
      'salt': read.salt,
      'iterations': read.rounds,
      'nonce': read.nonce,
      'aad': backupAad(backupHeader(read)),
      'inPath': box,
      'outPath': plain,
    });
    return await Isolate.run(
      () => decodeBackupPhotos(gunzipJsonFile(plain)),
    );
  } finally {
    work.forEach(_delete);
  }
}

/// A new empty file in the work folder, made by Swift with its protection
/// class, added to [work] to be deleted after.
Future<String> _workFile(MethodChannel channel, List<String> work) async {
  final path = await channel.invokeMethod<String>(createWorkFileMethod);
  if (path == null || path.isEmpty) {
    throw StateError('the phone made no work file');
  }
  work.add(path);
  return path;
}

/// [method] on [channel], Swift's answers as the app's own: the key not
/// opening it is [BackupWontOpen], a payload shorter than its tag
/// [NotABackup], anything else as it came (the usual "not done").
Future<void> _call(
  MethodChannel channel,
  String method,
  Map<String, Object?> arguments,
) async {
  try {
    await channel.invokeMethod<void>(method, arguments);
  } on PlatformException catch (e) {
    if (e.code == wontOpenCode) throw const BackupWontOpen();
    if (e.code == notABackupCode) throw const NotABackup();
    rethrow;
  }
}

bool _same(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void _delete(String path) {
  try {
    final file = File(path);
    if (file.existsSync()) file.deleteSync();
  } on FileSystemException {
    // The next start's sweep takes it.
  }
}
