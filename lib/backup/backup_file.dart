// Feature 21, the backup file (version 1): a person's journal, sealed with a
// password they choose, to move phones or keep a copy, with no account and no
// server. Free, like every other way out of the app.
//
// The file is one small JSON envelope:
//   {"format":"piggybow-backup","version":1,
//    "kdf":{"name":"argon2id","memoryKiB":…,"iterations":…,"parallelism":…,
//           "salt":"<base64>"},
//    "cipher":{"name":"aes-256-gcm","nonce":"<base64>"},
//    "payload":"<base64 ciphertext + 16-byte tag>"}
// Argon2id(password in NFC, salt) gives the AES-256-GCM key. The header (all
// of it but the payload, in this fixed order, no spaces) is the GCM's
// associated data, so changing any of it fails exactly as a wrong password
// does. The payload is gzip(JSON) of whatever is sealed; nothing about the
// journal is in the clear. A fresh random salt and nonce per file.
//
// Opening checks the format, the version and the KDF's bounds before any key
// is made, so a crafted file can't make the phone work for minutes.

import 'dart:convert';
import 'dart:io' show File, FileMode, FileSystemException, gzip;
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:unorm_dart/unorm_dart.dart' as unorm;

const backupFormat = 'piggybow-backup';

/// The envelope's version this build writes and the newest it reads.
const backupVersion = 1;

/// A larger file isn't a Piggybow backup.
const backupMaxBytes = 50 * 1024 * 1024;

/// How every backup file starts, whatever its version: [sealBackup] writes
/// the format first. The picker reads no further than this into a file
/// that starts otherwise.
const backupHeaderPrefix = '{"format":"$backupFormat"';

/// Argon2id's cost, carried in each file so later versions can raise it.
class BackupKdf {
  const BackupKdf({
    required this.memoryKiB,
    required this.iterations,
    required this.parallelism,
  });

  /// What version 1 writes: OWASP's Argon2id minimum (19 MiB, 2 passes, 1
  /// lane), kept as the setting rather than tuned to a phone's timing. A
  /// file sealed at another cost within [withinBounds] opens with its own.
  static const v1 = BackupKdf(memoryKiB: 19456, iterations: 2, parallelism: 1);

  final int memoryKiB;
  final int iterations;
  final int parallelism;

  /// What a version 1 file may ask for, checked before any key is made:
  /// costs near [v1]'s, at most 64 MiB, 4 passes and 4 lanes (Argon2 needs
  /// 8 KiB per lane at least). Pure-Dart Argon2id on a phone at more would
  /// take tens of seconds or run out of memory. A later version that raises
  /// the cost raises these with its own version number.
  bool get withinBounds =>
      parallelism >= 1 &&
      parallelism <= 4 &&
      memoryKiB >= 8 * parallelism &&
      memoryKiB <= 64 * 1024 &&
      iterations >= 1 &&
      iterations <= 4;
}

/// Why a file didn't open.
sealed class BackupException implements Exception {
  const BackupException();
}

/// The password doesn't open it, or the file was changed: AES-GCM can't tell
/// the two apart, and neither does the app.
final class BackupWontOpen extends BackupException {
  const BackupWontOpen();
}

/// Not a Piggybow backup (or one no build ever writes).
final class NotABackup extends BackupException {
  const NotABackup();
}

/// Made by a newer Piggybow: the app needs updating first.
final class BackupTooNew extends BackupException {
  const BackupTooNew();
}

/// Where the salt and the nonce come from; tests pass fixed ones.
typedef RandomBytes = List<int> Function(int length);

final _random = Random.secure();

List<int> _secureBytes(int length) => [
  for (var i = 0; i < length; i++) _random.nextInt(256),
];

final _aes = AesGcm.with256bits();

/// The header as [version] writes it: sealing passes [backupVersion], opening
/// the file's own version, so a later build still opens older files.
Map<String, Object?> _header(
  int version,
  BackupKdf kdf,
  List<int> salt,
  List<int> nonce,
) => {
  'format': backupFormat,
  'version': version,
      'kdf': {
        'name': 'argon2id',
        'memoryKiB': kdf.memoryKiB,
        'iterations': kdf.iterations,
        'parallelism': kdf.parallelism,
        'salt': base64.encode(salt),
      },
      'cipher': {'name': 'aes-256-gcm', 'nonce': base64.encode(nonce)},
    };

List<int> _aad(Map<String, Object?> header) => utf8.encode(jsonEncode(header));

/// The password in Unicode NFC, so "é" typed on any phone is the same bytes.
Future<SecretKey> _key(String password, List<int> salt, BackupKdf kdf) =>
    Argon2id(
      parallelism: kdf.parallelism,
      memory: kdf.memoryKiB,
      iterations: kdf.iterations,
      hashLength: 32,
    ).deriveKey(
      secretKey: SecretKey(utf8.encode(unorm.nfc(password))),
      nonce: salt,
    );

/// [data] (anything JSON can hold, and [BackupBytes]) as a backup file's
/// text. The file [sealBackupToFile] writes, as one string.
Future<String> sealBackup(
  Object? data,
  String password, {
  BackupKdf kdf = BackupKdf.v1,
  RandomBytes randomBytes = _secureBytes,
}) async {
  final text = BytesBuilder(copy: false);
  await _seal(data, password, kdf, randomBytes, text.add);
  return utf8.decode(text.takeBytes());
}

/// [data] sealed as [sealBackup] does, written to the file at [path] a piece
/// at a time: the whole file's text is never in memory, only its payload's
/// bytes. A file left half written by a failure is deleted.
Future<void> sealBackupToFile(
  String path,
  Object? data,
  String password, {
  BackupKdf kdf = BackupKdf.v1,
  RandomBytes randomBytes = _secureBytes,
}) async {
  final file = File(path);
  final out = file.openSync(mode: FileMode.writeOnly);
  try {
    await _seal(data, password, kdf, randomBytes, out.writeFromSync);
    out.closeSync();
  } on Object {
    out.closeSync();
    if (file.existsSync()) file.deleteSync();
    rethrow;
  }
}

/// Bytes a backup carries as base64 in its JSON (a receipt photo), read
/// only when the file reaches them, one at a time.
abstract class BackupBytes {
  const BackupBytes();

  Uint8List read();

  /// What JSON holds: the bytes in base64, made as the encoder reaches it.
  String toJson() => base64.encode(read());
}

Future<void> _seal(
  Object? data,
  String password,
  BackupKdf kdf,
  RandomBytes randomBytes,
  void Function(List<int> bytes) write,
) async {
  final salt = randomBytes(16);
  final nonce = randomBytes(12);
  final header = _header(backupVersion, kdf, salt, nonce);
  final box = await _aes.encrypt(
    gzipJson(data),
    secretKey: await _key(password, salt, kdf),
    nonce: nonce,
    aad: _aad(header),
  );
  writeSealedFile(header, box.cipherText, box.mac.bytes, write);
}

/// gzip of [data]'s JSON in UTF-8, made in chunks: the JSON text is never
/// whole in memory, and each [BackupBytes] is read as the encoder reaches
/// it. The same bytes as gzip.encode(utf8.encode(jsonEncode(data))).
@visibleForTesting
Uint8List gzipJson(Object? data) {
  final out = BytesBuilder(copy: false);
  final gz = gzip.encoder.startChunkedConversion(_Collect(out.add));
  JsonUtf8Encoder(null, null, 64 * 1024).startChunkedConversion(gz)
    ..add(data)
    ..close();
  return out.takeBytes();
}

class _Collect implements Sink<List<int>> {
  _Collect(this._add);

  final void Function(List<int> chunk) _add;

  @override
  void add(List<int> chunk) => _add(chunk);

  @override
  void close() {}
}

/// The file's bytes to [write], in pieces: the header's JSON with the
/// payload added last, the payload (the ciphertext, then the tag) in base64
/// a slice at a time. The same bytes as
/// jsonEncode({...header, 'payload': base64.encode(cipherText + tag)}).
@visibleForTesting
void writeSealedFile(
  Map<String, Object?> header,
  List<int> cipherText,
  List<int> tag,
  void Function(List<int> bytes) write, {
  int slice = 3 * 16 * 1024,
}) {
  assert(slice > 0 && slice % 3 == 0, 'slices of whole base64 groups');
  final head = jsonEncode(header);
  write(utf8.encode('${head.substring(0, head.length - 1)},"payload":"'));
  // [slice] is a multiple of 3, so only the last slice can end in padding.
  final split = cipherText.length;
  final total = split + tag.length;
  for (var start = 0; start < total; start += slice) {
    final end = min(start + slice, total);
    final bytes = Uint8List(end - start);
    if (start < split) {
      bytes.setRange(0, min(end, split) - start, cipherText, start);
    }
    if (end > split) {
      final from = max(start, split);
      bytes.setRange(from - start, end - start, tag, from - split);
    }
    write(ascii.encode(base64.encode(bytes)));
  }
  write(ascii.encode('"}'));
}

Uint8List _bytes(Object? value) {
  if (value is! String) throw const NotABackup();
  try {
    return base64.decode(value);
  } on FormatException {
    throw const NotABackup();
  }
}

/// What [file] holds, with [password]; throws a [BackupException] otherwise.
Future<Object?> openBackup(String file, String password) async {
  if (file.length > backupMaxBytes) throw const NotABackup();
  final Object? decoded;
  try {
    decoded = jsonDecode(file);
  } on FormatException {
    throw const NotABackup();
  }
  if (decoded is! Map<String, Object?>) throw const NotABackup();
  final params = _params(decoded);
  return _openPayload(params, _bytes(decoded['payload']), password);
}

/// What the file at [path] holds, with [password], as [openBackup] reads
/// its text. Its bytes are read once; a file laid out as [sealBackup] lays
/// one out has its payload decoded from them a slice at a time, and its
/// JSON decoded from the gunzipped bytes as they come. Any other file is
/// read whole, as [openBackup] reads it, so every file that opened before
/// still opens, and no other.
Future<Object?> openBackupFile(String path, String password) async {
  Uint8List? bytes;
  try {
    final file = File(path);
    if (file.lengthSync() > backupMaxBytes) throw const NotABackup();
    bytes = file.readAsBytesSync();
  } on FileSystemException {
    throw const NotABackup();
  }
  if (bytes.length > backupMaxBytes) throw const NotABackup();
  final laidOut = _laidOut(bytes);
  if (laidOut == null) {
    final String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      throw const NotABackup();
    }
    bytes = null;
    return openBackup(text, password);
  }
  final (header, from, to) = laidOut;
  final params = _params(header);
  // The payload's bytes, decoded from the file's; then the file's let go.
  final sealed = base64Slices(bytes, from, to);
  bytes = null;
  return _openPayload(params, sealed, password);
}

/// [bytes] as [sealBackup] lays a file out: the header's JSON, then
/// `,"payload":"`, the payload in base64 (padding only at its end), `"}`
/// and nothing after but whitespace. The header (parsed) and where the
/// payload's base64 starts and ends; null for any other file.
(Map<String, Object?>, int, int)? _laidOut(Uint8List bytes) {
  final key = _payloadKey;
  var at = -1;
  search:
  for (var i = 0; i + key.length <= bytes.length; i++) {
    for (var j = 0; j < key.length; j++) {
      if (bytes[i + j] != key[j]) continue search;
    }
    at = i;
    break;
  }
  if (at < 1) return null;
  var to = bytes.length;
  while (to > 0 && _isJsonSpace(bytes[to - 1])) {
    to--;
  }
  final from = at + key.length;
  if (to - from < 2 || bytes[to - 1] != 0x7D || bytes[to - 2] != 0x22) {
    return null;
  }
  to -= 2;
  final length = to - from;
  if (length <= 0 || length % 4 != 0) return null;
  for (var i = from; i < to; i++) {
    final c = bytes[i];
    if (c == 0x3D) {
      // "=" only as the last one or two.
      if (i < to - 2 || (i == to - 2 && bytes[to - 1] != 0x3D)) return null;
    } else if (!_isBase64(c)) {
      return null;
    }
  }
  final Object? header;
  try {
    header = jsonDecode('${utf8.decode(Uint8List.sublistView(bytes, 0, at))}}');
  } on FormatException {
    return null;
  }
  if (header is! Map<String, Object?>) return null;
  return (header, from, to);
}

final _payloadKey = ascii.encode(',"payload":"');

bool _isJsonSpace(int c) => c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09;

bool _isBase64(int c) =>
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    (c >= 0x30 && c <= 0x39) ||
    c == 0x2B ||
    c == 0x2F;

/// The base64 in [bytes] from [from] to [to] (checked as [_laidOut] does:
/// a multiple of 4 long, padding only at its end), decoded a slice at a
/// time into one buffer of its length.
@visibleForTesting
Uint8List base64Slices(
  Uint8List bytes,
  int from,
  int to, {
  int slice = 64 * 1024,
}) {
  assert(slice > 0 && slice % 4 == 0, 'slices of whole base64 groups');
  var padding = 0;
  if (bytes[to - 1] == 0x3D) padding++;
  if (bytes[to - 2] == 0x3D) padding++;
  final out = Uint8List((to - from) ~/ 4 * 3 - padding);
  // [slice] is a multiple of 4, so each slice decodes on its own.
  var written = 0;
  for (var start = from; start < to; start += slice) {
    final end = min(start + slice, to);
    final decoded = base64.decode(String.fromCharCodes(bytes, start, end));
    out.setRange(written, written + decoded.length, decoded);
    written += decoded.length;
  }
  return out;
}

typedef _Params = ({
  int version,
  BackupKdf kdf,
  Uint8List salt,
  Uint8List nonce,
});

/// The header's checks, in this order, before any key is made: what the
/// payload opens with. [BackupTooNew] for a newer version, [NotABackup] for
/// anything else this build doesn't write or allow.
_Params _params(Map<String, Object?> decoded) {
  if (decoded['format'] != backupFormat) throw const NotABackup();
  final version = decoded['version'];
  if (version is! int || version < 1) throw const NotABackup();
  if (version > backupVersion) throw const BackupTooNew();

  final kdfField = decoded['kdf'];
  final cipherField = decoded['cipher'];
  if (kdfField is! Map<String, Object?> ||
      cipherField is! Map<String, Object?>) {
    throw const NotABackup();
  }
  if (kdfField['name'] != 'argon2id' || cipherField['name'] != 'aes-256-gcm') {
    throw const NotABackup();
  }
  final memory = kdfField['memoryKiB'];
  final iterations = kdfField['iterations'];
  final parallelism = kdfField['parallelism'];
  if (memory is! int || iterations is! int || parallelism is! int) {
    throw const NotABackup();
  }
  final kdf = BackupKdf(
    memoryKiB: memory,
    iterations: iterations,
    parallelism: parallelism,
  );
  if (!kdf.withinBounds) throw const NotABackup();
  final salt = _bytes(kdfField['salt']);
  final nonce = _bytes(cipherField['nonce']);
  if (salt.length < 16 || salt.length > 64) throw const NotABackup();
  if (nonce.length != 12) throw const NotABackup();
  return (version: version, kdf: kdf, salt: salt, nonce: nonce);
}

/// The payload ([sealed]: the ciphertext, then the 16-byte tag) opened with
/// [password], gunzipped and decoded.
Future<Object?> _openPayload(
  _Params params,
  Uint8List sealed,
  String password,
) async {
  if (sealed.length < 16) throw const NotABackup();
  final clear = await _decrypt(params, sealed, password);
  try {
    return _gunzipJson(clear);
  } on FormatException {
    throw const NotABackup();
  }
}

Future<List<int>> _decrypt(
  _Params params,
  Uint8List sealed,
  String password,
) async {
  final (:version, :kdf, :salt, :nonce) = params;
  try {
    // Views into the payload's bytes, not copies of them.
    return await _aes.decrypt(
      SecretBox(
        Uint8List.sublistView(sealed, 0, sealed.length - 16),
        nonce: nonce,
        mac: Mac(Uint8List.sublistView(sealed, sealed.length - 16)),
      ),
      secretKey: await _key(password, salt, kdf),
      aad: _aad(_header(version, kdf, salt, nonce)),
    );
  } on SecretBoxAuthenticationError {
    throw const BackupWontOpen();
  }
}

/// [clear] gunzipped and decoded as JSON in UTF-8, a slice at a time: the
/// JSON text is never whole in memory. What
/// jsonDecode(utf8.decode(gzip.decode(clear))) gives.
Object? _gunzipJson(List<int> clear) {
  Object? result;
  final json = const Utf8Decoder()
      .fuse(const JsonDecoder())
      .startChunkedConversion(_Take((value) => result = value));
  final gz = gzip.decoder.startChunkedConversion(json);
  const slice = 64 * 1024;
  for (var start = 0; start < clear.length; start += slice) {
    gz.add(clear.sublist(start, min(start + slice, clear.length)));
  }
  gz.close();
  return result;
}

class _Take implements Sink<Object?> {
  _Take(this._take);

  final void Function(Object? value) _take;

  @override
  void add(Object? value) => _take(value);

  @override
  void close() {}
}
