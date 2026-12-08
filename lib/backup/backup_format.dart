// Feature 21, the backup file: a person's journal, sealed with a password
// they choose, to move phones or keep a copy, with no account and no server.
// Free, like every other way out of the app.
//
// The file is one small JSON envelope. Version 2, what this build writes
// (feature 40: the same file on Android and iPhone):
//   {"format":"piggybow-backup","version":2,
//    "kdf":{"name":"pbkdf2-hmac-sha256","iterations":…,"salt":"<base64>"},
//    "cipher":{"name":"aes-256-gcm","nonce":"<base64>"},
//    "payload":"<base64 ciphertext + 16-byte tag>"}
// Version 1, which Android still opens:
//   {"format":"piggybow-backup","version":1,
//    "kdf":{"name":"argon2id","memoryKiB":…,"iterations":…,"parallelism":…,
//           "salt":"<base64>"},
//    "cipher":…, "payload":…}
// The KDF (PBKDF2-HMAC-SHA256 made by the phone itself, or Argon2id in Dart
// for version 1) gives the AES-256-GCM key from the password in NFC and the
// salt. The header (all of it but the payload, in this fixed order, no
// spaces) is the GCM's associated data, so changing any of it fails exactly
// as a wrong password does. The payload is gzip(JSON) of whatever is sealed;
// nothing about the journal is in the clear. A fresh random salt and nonce
// per file.
//
// Opening checks the format, the version and the KDF's bounds (exactly the
// keys each version writes, nothing more) before any key is made, so a
// crafted file can't make the phone work for minutes.
//
// This file is the format without its cryptography: the header, its
// checks, the envelope, gzip(JSON) and the file handling. The iPhone's
// native path (backup_native.dart) uses only this; Dart's AES-GCM and
// Argon2id, which Android uses, are in backup_crypto_dart.dart, and no
// iPhone build carries them.

import 'dart:convert';
import 'dart:io'
    show File, FileMode, FileSystemException, RandomAccessFile, gzip;
import 'dart:math';
import 'dart:typed_data';

import 'package:unorm_dart/unorm_dart.dart' as unorm;

const backupFormat = 'piggybow-backup';

/// The envelope's version this build writes and the newest it reads.
const backupVersion = 2;

/// A larger file isn't a Piggybow backup.
const backupMaxBytes = 50 * 1024 * 1024;

/// How every backup file starts, whatever its version: sealing writes the
/// format first. The picker reads no further than this into a file that
/// starts otherwise.
const backupHeaderPrefix = '{"format":"$backupFormat"';

/// What version 2 writes: PBKDF2-HMAC-SHA256's rounds. A later change to it
/// is this constant and a test, inside [pbkdf2MinIterations] and
/// [pbkdf2MaxIterations], the rounds a file may ask for, checked before any
/// key is made.
const pbkdf2Iterations = 600000;
const pbkdf2MinIterations = 600000;
const pbkdf2MaxIterations = 2000000;

/// The salt a file may carry, in bytes (both versions).
const backupSaltMinBytes = 16;
const backupSaltMaxBytes = 64;

/// The longest password version 2's KDF takes, in UTF-8 bytes after NFC.
const backupPasswordMaxBytes = 4096;

/// The shortest payload there is: the 16-byte tag alone.
const backupTagBytes = 16;

/// The password as both versions' KDFs take it: Unicode NFC, then UTF-8, so
/// "é" typed on any phone is the same bytes.
List<int> backupPasswordBytes(String password) =>
    utf8.encode(unorm.nfc(password));

/// Whether [bytes] (what [backupPasswordBytes] gives) can be a version 2
/// file's password: at least one byte, at most [backupPasswordMaxBytes].
bool backupPasswordWithinBounds(List<int> bytes) =>
    bytes.isNotEmpty && bytes.length <= backupPasswordMaxBytes;

/// Version 2's KDF: PBKDF2-HMAC-SHA256 of [password] (the bytes
/// [backupPasswordBytes] gives) and [salt], [iterations] rounds, 32 bytes.
/// The phone's own (backup_flow.dart's nativePbkdf2), never Dart's.
typedef Pbkdf2 =
    Future<List<int>> Function(
      List<int> password,
      List<int> salt,
      int iterations,
    );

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

/// A version 1 file on a phone that opens only version 2 (an iPhone: its
/// Argon2id would be Dart's own encryption). Made again from the phone that
/// made it, updated, it opens.
final class BackupOlderVersion extends BackupException {
  const BackupOlderVersion();
}

/// Where the salt and the nonce come from; tests pass fixed ones.
typedef RandomBytes = List<int> Function(int length);

final _random = Random.secure();

/// [length] bytes from the platform's secure random source.
List<int> backupSecureBytes(int length) => [
  for (var i = 0; i < length; i++) _random.nextInt(256),
];

/// A new version 2 file's random parts: a fresh salt and nonce.
({Uint8List salt, Uint8List nonce}) newBackupSaltAndNonce({
  RandomBytes randomBytes = backupSecureBytes,
}) => (
  salt: Uint8List.fromList(randomBytes(16)),
  nonce: Uint8List.fromList(randomBytes(12)),
);

/// A file's header, checked: its version, its KDF's settings (Argon2id's
/// for version 1, PBKDF2's rounds for version 2), its salt and its nonce.
/// What a key is made from, and what the payload opens with.
typedef BackupParams = ({
  int version,
  BackupKdf? argon2,
  int? rounds,
  Uint8List salt,
  Uint8List nonce,
});

/// The header as [params] says: sealing writes this build's, opening
/// rebuilds the file's own from its checked values, so a later build still
/// opens older files. Version 1's is byte for byte what version 1 wrote.
Map<String, Object?> backupHeader(BackupParams params) => {
  'format': backupFormat,
  'version': params.version,
  'kdf': params.version == 1
      ? {
          'name': 'argon2id',
          'memoryKiB': params.argon2!.memoryKiB,
          'iterations': params.argon2!.iterations,
          'parallelism': params.argon2!.parallelism,
          'salt': base64.encode(params.salt),
        }
      : {
          'name': 'pbkdf2-hmac-sha256',
          'iterations': params.rounds,
          'salt': base64.encode(params.salt),
        },
  'cipher': {'name': 'aes-256-gcm', 'nonce': base64.encode(params.nonce)},
};

/// The GCM's associated data: [header]'s JSON in UTF-8, as written.
Uint8List backupAad(Map<String, Object?> header) =>
    utf8.encode(jsonEncode(header));

/// What [write] writes, into the file at [path]; deleted if it fails.
Future<void> writeBackupToFile(
  String path,
  Future<void> Function(void Function(List<int> bytes) write) write,
) async {
  final file = File(path);
  final out = file.openSync(mode: FileMode.writeOnly);
  try {
    await write(out.writeFromSync);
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

/// gzip of [data]'s JSON in UTF-8, made in chunks: the JSON text is never
/// whole in memory, and each [BackupBytes] is read as the encoder reaches
/// it. The same bytes as gzip.encode(utf8.encode(jsonEncode(data))).
Uint8List gzipJson(Object? data) {
  final out = BytesBuilder(copy: false);
  _gzipJsonTo(data, out.add);
  return out.takeBytes();
}

/// What [gzipJson] makes, written to the file at [path] as it's made (the
/// file opened for writing and emptied, never made again: on an iPhone it
/// is the one made with its protection class), so the whole of it is never
/// in memory.
void writeGzipJsonToFile(Object? data, String path) {
  final out = File(path).openSync(mode: FileMode.writeOnly);
  try {
    _gzipJsonTo(data, out.writeFromSync);
  } finally {
    out.closeSync();
  }
}

void _gzipJsonTo(Object? data, void Function(List<int> chunk) add) {
  final gz = gzip.encoder.startChunkedConversion(_Collect(add));
  JsonUtf8Encoder(null, null, 64 * 1024).startChunkedConversion(gz)
    ..add(data)
    ..close();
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
void writeSealedFile(
  Map<String, Object?> header,
  List<int> cipherText,
  List<int> tag,
  void Function(List<int> bytes) write, {
  int slice = 3 * 16 * 1024,
}) {
  assert(slice > 0 && slice % 3 == 0, 'slices of whole base64 groups');
  _writeHead(header, write);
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

/// The file [writeSealedFile] writes, its payload read from the file at
/// [boxPath] (the ciphertext, then the tag, as the iPhone's AES-GCM wrote
/// them) a slice at a time, into the file at [path]; nothing left at [path]
/// if it fails.
Future<void> writeSealedFileFrom(
  Map<String, Object?> header,
  String boxPath,
  String path, {
  int slice = 3 * 16 * 1024,
}) {
  assert(slice > 0 && slice % 3 == 0, 'slices of whole base64 groups');
  return writeBackupToFile(path, (write) async {
    final box = File(boxPath).openSync();
    try {
      final length = box.lengthSync();
      if (length < backupTagBytes) throw const NotABackup();
      _writeHead(header, write);
      final buffer = Uint8List(slice);
      for (var start = 0; start < length; start += slice) {
        final n = min(slice, length - start);
        if (box.readIntoSync(buffer, 0, n) != n) {
          throw const FileSystemException('the sealed bytes ended early');
        }
        write(ascii.encode(base64.encode(Uint8List.sublistView(buffer, 0, n))));
      }
      write(ascii.encode('"}'));
    } finally {
      box.closeSync();
    }
  });
}

void _writeHead(
  Map<String, Object?> header,
  void Function(List<int> bytes) write,
) {
  final head = jsonEncode(header);
  write(utf8.encode('${head.substring(0, head.length - 1)},"payload":"'));
}

/// A JSON value's base64, as any base64 decoder reads it; [NotABackup] if
/// it isn't base64.
Uint8List backupBytesField(Object? value) {
  if (value is! String) throw const NotABackup();
  try {
    return base64.decode(value);
  } on FormatException {
    throw const NotABackup();
  }
}

/// Standard base64 only: its alphabet, whole groups, padding only at the
/// end, and nothing the decoder would forgive (the URL-safe alphabet, no
/// padding, bits left over), so a value reads only as it was written.
Uint8List _strictBytes(Object? value) {
  if (value is! String || !_base64.hasMatch(value)) throw const NotABackup();
  final bytes = backupBytesField(value);
  if (base64.encode(bytes) != value) throw const NotABackup();
  return bytes;
}

final _base64 = RegExp(
  r'^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$',
);

/// [file]'s whole text as JSON: what a backup file not laid out as sealing
/// lays one out is read as. [NotABackup] if it isn't a JSON object.
Map<String, Object?> backupJson(String file) {
  if (file.length > backupMaxBytes) throw const NotABackup();
  final Object? decoded;
  try {
    decoded = jsonDecode(file);
  } on FormatException {
    throw const NotABackup();
  }
  if (decoded is! Map<String, Object?>) throw const NotABackup();
  return decoded;
}

/// The checked header of the backup file at [path], read as opening reads
/// it (its first bytes, or the whole file if laid out otherwise), without a
/// key: what version 2's key is made from.
Future<BackupParams> peekBackupParams(String path) async {
  final RandomAccessFile file;
  try {
    file = File(path).openSync();
  } on FileSystemException {
    throw const NotABackup();
  }
  try {
    final length = file.lengthSync();
    if (length > backupMaxBytes) throw const NotABackup();
    if (backupLayout(file, length) case (final header, _, _)) {
      return checkBackupParams(header, withPayload: false);
    }
    return checkBackupParams(
      backupJson(_wholeText(file, length)),
      withPayload: true,
    );
  } on FileSystemException {
    throw const NotABackup();
  } finally {
    file.closeSync();
  }
}

String _wholeText(RandomAccessFile file, int length) {
  file.setPositionSync(0);
  try {
    return utf8.decode(file.readSync(length));
  } on FormatException {
    throw const NotABackup();
  }
}

/// The backup file at [path]'s payload (the ciphertext, then the tag),
/// decoded into the file at [outPath] a slice at a time (opened for writing
/// and emptied, never made again), and its checked header: what the
/// iPhone's AES-GCM opens. [NotABackup] for anything opening would refuse
/// before the key, a payload shorter than the tag included.
BackupParams writeBackupPayloadToFile(String path, String outPath) {
  final RandomAccessFile file;
  try {
    file = File(path).openSync();
  } on FileSystemException {
    throw const NotABackup();
  }
  try {
    final length = file.lengthSync();
    if (length > backupMaxBytes) throw const NotABackup();
    final out = File(outPath).openSync(mode: FileMode.writeOnly);
    try {
      if (backupLayout(file, length) case (final header, final from, final end)) {
        final params = checkBackupParams(header, withPayload: false);
        final size = _payloadSize(file, from, end);
        if (size == null || size < backupTagBytes) throw const NotABackup();
        var written = 0;
        final ok = _decodePayload(file, from, end, 64 * 1024, (bytes) {
          out.writeFromSync(bytes);
          written += bytes.length;
        });
        if (!ok || written != size) throw const NotABackup();
        return params;
      }
      final decoded = backupJson(_wholeText(file, length));
      final params = checkBackupParams(decoded, withPayload: true);
      final sealed = backupBytesField(decoded['payload']);
      if (sealed.length < backupTagBytes) throw const NotABackup();
      out.writeFromSync(sealed);
      return params;
    } finally {
      out.closeSync();
    }
  } on FileSystemException {
    throw const NotABackup();
  } finally {
    file.closeSync();
  }
}

/// How far into a file its header is looked for, and how far from its end
/// its close.
const _headBytes = 64 * 1024;
const _tailBytes = 4 * 1024;

/// [file] (of [length] bytes) as sealing lays a file out: the header's JSON
/// in its first bytes, then `,"payload":"`, the payload in base64 (a
/// multiple of 4 long), `"}` and nothing after but whitespace. The header
/// (parsed) and where the payload's base64 starts and ends; null for any
/// other file. The payload itself is checked as it's read ([payloadFrom]).
(Map<String, Object?>, int, int)? backupLayout(
  RandomAccessFile file,
  int length,
) {
  file.setPositionSync(0);
  final head = file.readSync(min(length, _headBytes));
  final key = _payloadKey;
  var at = -1;
  search:
  for (var i = 0; i + key.length <= head.length; i++) {
    for (var j = 0; j < key.length; j++) {
      if (head[i + j] != key[j]) continue search;
    }
    at = i;
    break;
  }
  if (at < 1) return null;
  final from = at + key.length;
  final tailFrom = max(from, length - _tailBytes);
  file.setPositionSync(tailFrom);
  final tail = file.readSync(length - tailFrom);
  var to = tail.length;
  while (to > 0 && _isJsonSpace(tail[to - 1])) {
    to--;
  }
  if (to < 2 || tail[to - 1] != 0x7D || tail[to - 2] != 0x22) return null;
  final end = tailFrom + to - 2;
  if (end - from <= 0 || (end - from) % 4 != 0) return null;
  final Object? header;
  try {
    header = jsonDecode('${utf8.decode(Uint8List.sublistView(head, 0, at))}}');
  } on FormatException {
    return null;
  }
  if (header is! Map<String, Object?>) return null;
  return (header, from, end);
}

final _payloadKey = ascii.encode(',"payload":"');

bool _isJsonSpace(int c) => c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09;

bool _isBase64(int c) =>
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    (c >= 0x30 && c <= 0x39) ||
    c == 0x2B ||
    c == 0x2F;

/// The base64 in [file] from [from] to [end] (a multiple of 4 long), read
/// and decoded a slice at a time into one buffer of its length, each slice
/// checked as it's read: the base64 alphabet only, "=" only as the last one
/// or two, and no bits left over before it. Null when it isn't so.
Uint8List? payloadFrom(
  RandomAccessFile file,
  int from,
  int end, {
  int slice = 64 * 1024,
}) {
  assert(slice > 0 && slice % 4 == 0, 'slices of whole base64 groups');
  final size = _payloadSize(file, from, end);
  if (size == null) return null;
  final out = Uint8List(size);
  var written = 0;
  final ok = _decodePayload(file, from, end, slice, (decoded) {
    if (written + decoded.length > size) return;
    out.setRange(written, written + decoded.length, decoded);
    written += decoded.length;
  });
  return ok && written == size ? out : null;
}

/// The decoded length of the base64 in [file] from [from] to [end], by its
/// padding; null if its padding isn't base64's.
int? _payloadSize(RandomAccessFile file, int from, int end) {
  file.setPositionSync(end - 2);
  final last = file.readSync(2);
  if (last.length != 2) return null;
  var padding = 0;
  if (last[1] == 0x3D) padding++;
  if (last[0] == 0x3D) {
    if (padding == 0) return null;
    padding++;
  }
  return (end - from) ~/ 4 * 3 - padding;
}

/// The base64 in [file] from [from] to [end], decoded a [slice] at a time
/// to [emit], each slice checked as [payloadFrom] says. False when it isn't
/// base64 as written.
bool _decodePayload(
  RandomAccessFile file,
  int from,
  int end,
  int slice,
  void Function(Uint8List decoded) emit,
) {
  file.setPositionSync(end - 2);
  final last = file.readSync(2);
  final padding = (last.length == 2 && last[1] == 0x3D ? 1 : 0) +
      (last.length == 2 && last[0] == 0x3D ? 1 : 0);
  final buffer = Uint8List(slice);
  file.setPositionSync(from);
  // [slice] is a multiple of 4, so each slice decodes on its own.
  for (var start = from; start < end; start += slice) {
    final n = min(slice, end - start);
    if (file.readIntoSync(buffer, 0, n) != n) return false;
    for (var i = 0; i < n; i++) {
      final c = buffer[i];
      if (c == 0x3D ? start + i < end - padding : !_isBase64(c)) return false;
    }
    final Uint8List decoded;
    try {
      decoded = base64.decode(String.fromCharCodes(buffer, 0, n));
    } on FormatException {
      // Bits left over before the padding: the whole read says so.
      return false;
    }
    emit(decoded);
  }
  return true;
}

/// Whether [map] has exactly [keys], no more and no fewer.
bool _exactly(Map<String, Object?> map, Set<String> keys) =>
    map.length == keys.length && map.keys.every(keys.contains);

/// The header's checks, in this order, before any key is made: what the
/// payload opens with. Exactly the keys each version writes, at every level
/// ([withPayload]: the whole file's, with its payload), each of its type;
/// each version's own KDF and no other; every bound. [BackupTooNew] for a
/// newer version, [NotABackup] for anything else this build doesn't write
/// or allow.
BackupParams checkBackupParams(
  Map<String, Object?> decoded, {
  required bool withPayload,
}) {
  if (decoded['format'] != backupFormat) throw const NotABackup();
  final version = decoded['version'];
  if (version is! int || version < 1) throw const NotABackup();
  if (version > backupVersion) throw const BackupTooNew();
  if (!_exactly(decoded, {
    'format',
    'version',
    'kdf',
    'cipher',
    if (withPayload) 'payload',
  })) {
    throw const NotABackup();
  }

  final kdfField = decoded['kdf'];
  final cipherField = decoded['cipher'];
  if (kdfField is! Map<String, Object?> ||
      cipherField is! Map<String, Object?>) {
    throw const NotABackup();
  }
  if (!_exactly(cipherField, {'name', 'nonce'}) ||
      cipherField['name'] != 'aes-256-gcm') {
    throw const NotABackup();
  }

  BackupKdf? argon2;
  int? rounds;
  if (version == 1) {
    if (!_exactly(kdfField, {
          'name',
          'memoryKiB',
          'iterations',
          'parallelism',
          'salt',
        }) ||
        kdfField['name'] != 'argon2id') {
      throw const NotABackup();
    }
    final memory = kdfField['memoryKiB'];
    final iterations = kdfField['iterations'];
    final parallelism = kdfField['parallelism'];
    if (memory is! int || iterations is! int || parallelism is! int) {
      throw const NotABackup();
    }
    argon2 = BackupKdf(
      memoryKiB: memory,
      iterations: iterations,
      parallelism: parallelism,
    );
    if (!argon2.withinBounds) throw const NotABackup();
  } else {
    if (!_exactly(kdfField, {'name', 'iterations', 'salt'}) ||
        kdfField['name'] != 'pbkdf2-hmac-sha256') {
      throw const NotABackup();
    }
    final iterations = kdfField['iterations'];
    if (iterations is! int || !pbkdf2RoundsWithinBounds(iterations)) {
      throw const NotABackup();
    }
    rounds = iterations;
  }
  final salt = _strictBytes(kdfField['salt']);
  final nonce = _strictBytes(cipherField['nonce']);
  if (!backupSaltWithinBounds(salt.length)) throw const NotABackup();
  if (nonce.length != 12) throw const NotABackup();
  return (
    version: version,
    argon2: argon2,
    rounds: rounds,
    salt: salt,
    nonce: nonce,
  );
}

/// The rounds a version 2 file may ask for.
bool pbkdf2RoundsWithinBounds(int rounds) =>
    rounds >= pbkdf2MinIterations && rounds <= pbkdf2MaxIterations;

/// The salt a file may carry, by its length in bytes.
bool backupSaltWithinBounds(int bytes) =>
    bytes >= backupSaltMinBytes && bytes <= backupSaltMaxBytes;

/// [clear] gunzipped and decoded as JSON in UTF-8, a slice at a time: the
/// JSON text is never whole in memory. What
/// jsonDecode(utf8.decode(gzip.decode(clear))) gives. [FormatException] if
/// it isn't gzip of JSON.
Object? gunzipJson(List<int> clear) {
  Object? result;
  final gz = _gunzipJsonSink((value) => result = value);
  const slice = 64 * 1024;
  for (var start = 0; start < clear.length; start += slice) {
    gz.add(clear.sublist(start, min(start + slice, clear.length)));
  }
  gz.close();
  return result;
}

/// The file at [path] gunzipped and decoded as [gunzipJson] does, read a
/// slice at a time. [NotABackup] if it isn't gzip of JSON.
Object? gunzipJsonFile(String path) {
  Object? result;
  final file = File(path).openSync();
  try {
    final gz = _gunzipJsonSink((value) => result = value);
    final buffer = Uint8List(64 * 1024);
    while (true) {
      final n = file.readIntoSync(buffer);
      if (n == 0) break;
      gz.add(Uint8List.fromList(Uint8List.sublistView(buffer, 0, n)));
    }
    gz.close();
  } on FormatException {
    throw const NotABackup();
  } finally {
    file.closeSync();
  }
  return result;
}

ByteConversionSink _gunzipJsonSink(void Function(Object? value) take) {
  final json = const Utf8Decoder()
      .fuse(const JsonDecoder())
      .startChunkedConversion(_Take(take));
  return gzip.decoder.startChunkedConversion(json);
}

class _Take implements Sink<Object?> {
  _Take(this._take);

  final void Function(Object? value) _take;

  @override
  void add(Object? value) => _take(value);

  @override
  void close() {}
}
