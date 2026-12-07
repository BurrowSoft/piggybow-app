// The backup file's cryptography in Dart (package:cryptography): AES-256-GCM
// for both versions and version 1's Argon2id. Android uses it, with the
// version 2 key made by the phone itself (backup_flow.dart's nativePbkdf2).
// No iPhone build carries it: there the phone's own AES-GCM and PBKDF2 do it
// (backup_native.dart, BackupCryptoCore.swift), and the format is
// backup_format.dart's either way.

import 'dart:convert';
import 'dart:io' show File, FileSystemException, RandomAccessFile;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'backup_format.dart';

final _aes = AesGcm.with256bits();

/// Version 1's key: Argon2id in Dart.
Future<SecretKey> _argon2Key(String password, List<int> salt, BackupKdf kdf) =>
    Argon2id(
      parallelism: kdf.parallelism,
      memory: kdf.memoryKiB,
      iterations: kdf.iterations,
      hashLength: 32,
    ).deriveKey(
      secretKey: SecretKey(backupPasswordBytes(password)),
      nonce: salt,
    );

/// [data] (anything JSON can hold, and [BackupBytes]) as a version 1 backup
/// file's text. This build writes version 2 ([sealBackupV2ToFile]); version
/// 1 files are made only by tests, to check that they still open.
@visibleForTesting
Future<String> sealBackup(
  Object? data,
  String password, {
  BackupKdf kdf = BackupKdf.v1,
  RandomBytes randomBytes = backupSecureBytes,
}) async {
  final text = BytesBuilder(copy: false);
  await _sealV1(data, password, kdf, randomBytes, text.add);
  return utf8.decode(text.takeBytes());
}

/// [data] sealed as [sealBackup] does (version 1), written to the file at
/// [path] a piece at a time.
@visibleForTesting
Future<void> sealBackupToFile(
  String path,
  Object? data,
  String password, {
  BackupKdf kdf = BackupKdf.v1,
  RandomBytes randomBytes = backupSecureBytes,
}) => writeBackupToFile(
  path,
  (write) => _sealV1(data, password, kdf, randomBytes, write),
);

/// [data] sealed as version 2 with [key] (Pbkdf2's 32 bytes, made for
/// [salt] at [rounds] before: the key comes from the phone, outside this
/// isolate), written to the file at [path] a piece at a time: the whole
/// file's text is never in memory, only its payload's bytes. A file left
/// half written by a failure is deleted.
Future<void> sealBackupV2ToFile(
  String path,
  Object? data, {
  required List<int> key,
  required Uint8List salt,
  required Uint8List nonce,
  int rounds = pbkdf2Iterations,
}) => writeBackupToFile(
  path,
  (write) => _sealWith(
    data,
    (version: 2, argon2: null, rounds: rounds, salt: salt, nonce: nonce),
    SecretKey(key),
    write,
  ),
);

/// [data] sealed as [sealBackupV2ToFile] does, as one string.
Future<String> sealBackupV2(
  Object? data, {
  required List<int> key,
  required Uint8List salt,
  required Uint8List nonce,
  int rounds = pbkdf2Iterations,
}) async {
  final text = BytesBuilder(copy: false);
  await _sealWith(
    data,
    (version: 2, argon2: null, rounds: rounds, salt: salt, nonce: nonce),
    SecretKey(key),
    text.add,
  );
  return utf8.decode(text.takeBytes());
}

Future<void> _sealV1(
  Object? data,
  String password,
  BackupKdf kdf,
  RandomBytes randomBytes,
  void Function(List<int> bytes) write,
) async {
  final salt = Uint8List.fromList(randomBytes(16));
  final nonce = Uint8List.fromList(randomBytes(12));
  // The key first: Argon2id's memory is let go before the payload is built.
  final key = await _argon2Key(password, salt, kdf);
  await _sealWith(
    data,
    (version: 1, argon2: kdf, rounds: null, salt: salt, nonce: nonce),
    key,
    write,
  );
}

Future<void> _sealWith(
  Object? data,
  BackupParams params,
  SecretKey key,
  void Function(List<int> bytes) write,
) async {
  final header = backupHeader(params);
  final box = await _aes.encrypt(
    gzipJson(data),
    secretKey: key,
    nonce: params.nonce,
    aad: backupAad(header),
  );
  writeSealedFile(header, box.cipherText, box.mac.bytes, write);
}

/// What [file] holds, with [password] (version 1) or [v2Key] (version 2:
/// the phone's Pbkdf2, made for the file's own salt and rounds, which
/// [peekBackupParams] gives); throws a [BackupException] otherwise.
Future<Object?> openBackup(
  String file,
  String password, {
  List<int>? v2Key,
}) async {
  final decoded = backupJson(file);
  final params = checkBackupParams(decoded, withPayload: true);
  final sealed = backupBytesField(decoded['payload']);
  return _openPayload(params, sealed, await _keyFor(params, password, v2Key));
}

/// The key [params] needs: Argon2id's from [password] for version 1, or
/// [v2Key] for version 2, which only the phone makes.
Future<SecretKey> _keyFor(
  BackupParams params,
  String password,
  List<int>? v2Key,
) async {
  if (params.version == 1) {
    return _argon2Key(password, params.salt, params.argon2!);
  }
  if (v2Key == null || v2Key.length != 32) {
    throw StateError("a version ${params.version} file needs the phone's key");
  }
  return SecretKey(v2Key);
}

/// What the file at [path] holds, with [password], as [openBackup] reads
/// its text. A file laid out as sealing lays one out is read in pieces: its
/// header from its first bytes, then the key made (Argon2id's memory let go
/// before any large buffer), then its payload decoded from the file a slice
/// at a time, and its JSON decoded from the gunzipped bytes as they come.
/// Any other file is read whole, as [openBackup] reads it, so every file
/// that opened before still opens, and no other.
Future<Object?> openBackupFile(
  String path,
  String password, {
  List<int>? v2Key,
}) async {
  final RandomAccessFile file;
  try {
    file = File(path).openSync();
  } on FileSystemException {
    throw const NotABackup();
  }
  BackupParams? params;
  SecretKey? key;
  Uint8List? sealed;
  String? whole;
  try {
    final length = file.lengthSync();
    if (length > backupMaxBytes) throw const NotABackup();
    if (backupLayout(file, length) case (final header, final from, final end)) {
      params = checkBackupParams(header, withPayload: false);
      key = await _keyFor(params, password, v2Key);
      sealed = payloadFrom(file, from, end);
    }
    if (sealed == null) {
      file.setPositionSync(0);
      try {
        whole = utf8.decode(file.readSync(length));
      } on FormatException {
        throw const NotABackup();
      }
    }
  } on FileSystemException {
    throw const NotABackup();
  } finally {
    file.closeSync();
  }
  if (whole != null) return openBackup(whole, password, v2Key: v2Key);
  return _openPayload(params!, sealed!, key!);
}

/// The payload ([sealed]: the ciphertext, then the 16-byte tag) opened with
/// [key], gunzipped and decoded.
Future<Object?> _openPayload(
  BackupParams params,
  Uint8List sealed,
  SecretKey key,
) async {
  if (sealed.length < backupTagBytes) throw const NotABackup();
  final clear = await _decrypt(params, sealed, key);
  try {
    return gunzipJson(clear);
  } on FormatException {
    throw const NotABackup();
  }
}

Future<List<int>> _decrypt(
  BackupParams params,
  Uint8List sealed,
  SecretKey key,
) async {
  try {
    // Views into the payload's bytes, not copies of them.
    return await _aes.decrypt(
      SecretBox(
        Uint8List.sublistView(sealed, 0, sealed.length - backupTagBytes),
        nonce: params.nonce,
        mac: Mac(Uint8List.sublistView(sealed, sealed.length - backupTagBytes)),
      ),
      secretKey: key,
      aad: backupAad(backupHeader(params)),
    );
  } on SecretBoxAuthenticationError {
    throw const BackupWontOpen();
  }
}
