import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/backup/backup_file.dart';

/// The backup file made and read in pieces, so a backup with photos never
/// holds the whole file's text in memory: the same file, byte for byte, as
/// version 1 makes whole, and the same answer out of every file as reading
/// its text whole gives.
void main() {
  // Small enough for CI; the format, not the cost, is what's checked here.
  const fast = BackupKdf(memoryKiB: 64, iterations: 1, parallelism: 1);

  /// The same "random" bytes every time, as backup_file_test's.
  List<int> fixed(int length) => [for (var i = 0; i < length; i++) i * 7];

  /// [n] bytes that don't compress (a JPEG's don't), the same every run.
  Uint8List noise(int n, int seed) {
    final random = Random(seed);
    return Uint8List.fromList([for (var i = 0; i < n; i++) random.nextInt(256)]);
  }

  final journal = <String, Object?>{
    'schema': 1,
    'entries': [
      {
        'id': 'e1',
        'type': 'spent',
        'amount_minor': 999999999999,
        'currency': 'THB',
        'local_date': '2026-10-01',
        'note': 'ข้าวมันไก่ กับเพื่อน 🐷 "quoted" \\ and a tab\there',
      },
    ],
  };

  /// [journal] with photos of [sizes] bytes each, as [BackupBytes].
  Map<String, Object?> withPhotos(List<int> sizes) => {
    ...journal,
    'photos': [
      for (var i = 0; i < sizes.length; i++)
        {'id': 'p$i', 'jpeg': _Memory(noise(sizes[i], i))},
    ],
  };

  /// [data] with every [BackupBytes] as the base64 string it stands for.
  Object? eager(Object? data) => switch (data) {
    BackupBytes() => base64.encode(data.read()),
    Map() => {for (final MapEntry(:key, :value) in data.entries) key: eager(value)},
    List() => [for (final value in data) eager(value)],
    _ => data,
  };

  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('backup_stream'));
  tearDown(() => temp.deleteSync(recursive: true));

  var files = 0;
  String write(List<int> bytes) {
    final file = File('${temp.path}/f${++files}.piggybow')..writeAsBytesSync(bytes);
    return file.path;
  }

  group('made in pieces: the same bytes', () {
    test('gzip of the JSON in UTF-8, made in chunks, is gzip of it made whole', () {
      final big = {
        'entries': [
          for (var i = 0; i < 10000; i++) {'id': 'e$i', 'note': 'note $i ✨', 'amount_minor': i * 1234},
        ],
      };
      for (final data in [journal, big, eager(withPhotos([300000, 70000, 1]))]) {
        expect(gzipJson(data), gzip.encode(utf8.encode(jsonEncode(data))));
      }
    });

    test('a BackupBytes is read once, when the encoder reaches it, and written as its base64', () {
      final data = withPhotos([200000, 5]);
      expect(gzipJson(data), gzip.encode(utf8.encode(jsonEncode(eager(data)))));
      final photos = [for (final p in data['photos']! as List) (p as Map)['jpeg'] as _Memory];
      // eager() read each once too.
      expect([for (final p in photos) p.reads], [2, 2]);
    });

    test('the file written in slices is the header with the payload added last, '
        'wherever the ciphertext ends in a slice', () {
      final header = <String, Object?>{
        'format': backupFormat,
        'version': 1,
        'cipher': {'name': 'aes-256-gcm', 'nonce': 'AAECAwQFBgcICQoL'},
      };
      final tag = [for (var i = 0; i < 16; i++) 200 + i];
      for (final slice in [3, 6, 9, 48]) {
        for (var n = 0; n <= 40; n++) {
          final cipherText = noise(n, n);
          final out = BytesBuilder();
          writeSealedFile(header, cipherText, tag, out.add, slice: slice);
          expect(
            utf8.decode(out.takeBytes()),
            jsonEncode({
              ...header,
              'payload': base64.encode([...cipherText, ...tag]),
            }),
            reason: 'slice $slice, $n bytes of ciphertext',
          );
        }
      }
    });

    test('the whole file is what version 1 makes: AES-256-GCM over gzip of the '
        'JSON, the header as its associated data, the payload last', () async {
      final data = withPhotos([150000, 40000]);
      final file = await sealBackup(data, 'correct horse', kdf: fast, randomBytes: fixed);

      // Made here whole, with the cryptography package alone.
      final salt = fixed(16);
      final nonce = fixed(12);
      final header = {
        'format': 'piggybow-backup',
        'version': 1,
        'kdf': {
          'name': 'argon2id',
          'memoryKiB': 64,
          'iterations': 1,
          'parallelism': 1,
          'salt': base64.encode(salt),
        },
        'cipher': {'name': 'aes-256-gcm', 'nonce': base64.encode(nonce)},
      };
      final key = await Argon2id(
        parallelism: 1,
        memory: 64,
        iterations: 1,
        hashLength: 32,
      ).deriveKey(secretKey: SecretKey(utf8.encode('correct horse')), nonce: salt);
      final box = await AesGcm.with256bits().encrypt(
        gzip.encode(utf8.encode(jsonEncode(eager(data)))),
        secretKey: key,
        nonce: nonce,
        aad: utf8.encode(jsonEncode(header)),
      );
      expect(
        file,
        jsonEncode({
          ...header,
          'payload': base64.encode([...box.cipherText, ...box.mac.bytes]),
        }),
      );
    });

    test('written to a file, the same bytes as the string', () async {
      final data = withPhotos([120000]);
      final path = '${temp.path}/out.piggybow';
      await sealBackupToFile(path, data, 'correct horse', kdf: fast, randomBytes: fixed);
      expect(
        File(path).readAsBytesSync(),
        utf8.encode(await sealBackup(data, 'correct horse', kdf: fast, randomBytes: fixed)),
      );
    });

    test('a photo that cannot be read: the backup fails, and leaves no file', () async {
      final path = '${temp.path}/out.piggybow';
      await expectLater(
        sealBackupToFile(path, {'jpeg': _Gone()}, 'correct horse', kdf: fast, randomBytes: fixed),
        // The encoder's error, the file's own inside it.
        throwsA(
          isA<JsonUnsupportedObjectError>().having((e) => e.cause, 'cause', isA<FileSystemException>()),
        ),
      );
      expect(File(path).existsSync(), isFalse);
    });
  });

  group('read in pieces: the same answer', () {
    test('the payload read from the file in slices is base64.decode, at every '
        'length and slice; anything but base64 padded at its end is refused', () {
      Uint8List? fromFile(String b64, int slice) {
        final file = File(write(ascii.encode('xx$b64"}'))).openSync();
        try {
          return payloadFrom(file, 2, 2 + b64.length, slice: slice);
        } finally {
          file.closeSync();
        }
      }

      for (final slice in [4, 8, 12, 64]) {
        for (var n = 1; n <= 40; n++) {
          final b64 = base64.encode(noise(n, n));
          expect(fromFile(b64, slice), base64.decode(b64), reason: 'slice $slice, $n bytes');
        }
      }
      for (final b64 in ['QUJD==QUJD', 'QUJDRA=A', 'QUJ-RA==', 'QUJ_', 'QUJ\\', 'QU"D', 'QUJDQR==', 'QUJDQUI=QUJD']) {
        expect(fromFile(b64, 4), isNull, reason: b64);
      }
    });

    test('a file as version 1 writes it opens from its bytes: photos and all', () async {
      final data = withPhotos([250000, 3000, 0]);
      final path = '${temp.path}/out.piggybow';
      await sealBackupToFile(path, data, 'correct horse', kdf: fast, randomBytes: fixed);
      expect(await openBackupFile(path, 'correct horse'), eager(data));
    });

    test('the version 1 fixture opens from its bytes', () async {
      final opened = await openBackupFile('test/fixtures/backup/v1.piggybow', 'correct horse');
      expect(opened, await openBackup(File('test/fixtures/backup/v1.piggybow').readAsStringSync(), 'correct horse'));
    });

    /// What reading [bytes] whole gives (its text, then openBackup), and what
    /// openBackupFile gives: a value, or the kind of failure.
    Future<(Object?, Object?)> both(List<int> bytes, [String password = 'correct horse']) async {
      Future<Object?> outcome(Future<Object?> Function() open) async {
        try {
          return await open();
        } on BackupException catch (error) {
          return error.runtimeType;
        }
      }

      final whole = await outcome(() async {
        final String text;
        try {
          text = utf8.decode(bytes);
        } on FormatException {
          throw const NotABackup();
        }
        return openBackup(text, password);
      });
      final pieces = await outcome(() => openBackupFile(write(bytes), password));
      return (whole, pieces);
    }

    test('every other file gives what reading it whole gives', () async {
      final good = await sealBackup(withPhotos([30000]), 'correct horse', kdf: fast, randomBytes: fixed);
      final m = jsonDecode(good) as Map<String, Object?>;
      final payload = m['payload']! as String;
      final head = good.substring(0, good.indexOf(',"payload":"'));
      final cut = payload.length ~/ 2 ~/ 4 * 4;
      final flipped = base64.decode(payload)..[10] ^= 1;
      final variants = <String, List<int>>{
        'as written': utf8.encode(good),
        'a newline after it': utf8.encode('$good\n'),
        'spaces and newlines throughout': utf8.encode(const JsonEncoder.withIndent('  ').convert(m)),
        'the payload first': utf8.encode(jsonEncode({'payload': payload, ...m..remove('payload')})),
        'the payload with its slashes escaped': utf8.encode('$head,"payload":"${payload.replaceAll('/', r'\/')}"}'),
        'the payload in base64url': utf8.encode('$head,"payload":"${payload.replaceAll('+', '-').replaceAll('/', '_')}"}'),
        'padding in the middle': utf8.encode('$head,"payload":"${payload.substring(0, cut)}AA==${payload.substring(cut)}"}'),
        'bits left over before the padding': utf8.encode('$head,"payload":"${payload.substring(0, payload.length - 4)}QR=="}'),
        'one character short': utf8.encode('$head,"payload":"${payload.substring(1)}"}'),
        'cut short': utf8.encode('$head,"payload":"${payload.substring(0, cut)}'),
        'an empty payload': utf8.encode('$head,"payload":""}'),
        'a bogus payload, then the real one': utf8.encode('$head,"payload":"AAAA","payload":"$payload"}'),
        'the real payload, then a bogus one': utf8.encode('$head,"payload":"$payload","payload":"AAAA"}'),
        'a changed payload': utf8.encode('$head,"payload":"${base64.encode(flipped)}"}'),
        'a newer version': utf8.encode('${head.replaceFirst('"version":1', '"version":${backupVersion + 1}')},"payload":"$payload"}'),
        'no header at all': utf8.encode('{,"payload":"$payload"}'),
        'a header that is not an object': utf8.encode('[1,"payload":"$payload"}'),
        'not UTF-8': [...utf8.encode(head.substring(0, 20)), 0xFF, ...utf8.encode(good.substring(20))],
        'not JSON': utf8.encode('{"format":"piggybow-backup" and more'),
      };
      for (final MapEntry(:key, :value) in variants.entries) {
        final (whole, pieces) = await both(value);
        expect(pieces, whole, reason: key);
      }
      // And with the wrong password.
      final (whole, pieces) = await both(utf8.encode(good), 'wrong horse');
      expect((whole, pieces), (BackupWontOpen, BackupWontOpen));
      // The ones that open, open to the journal.
      expect((await both(variants['as written']!)).$2, eager(withPhotos([30000])));
      expect((await both(variants['spaces and newlines throughout']!)).$2, eager(withPhotos([30000])));
    });

    test('no file there, or one larger than the cap: not a backup', () async {
      await expectLater(openBackupFile('${temp.path}/none', 'pw'), throwsA(isA<NotABackup>()));
      final big = File('${temp.path}/big')..writeAsBytesSync(Uint8List(backupMaxBytes + 1));
      await expectLater(openBackupFile(big.path, 'pw'), throwsA(isA<NotABackup>()));
    });
  });
}

/// Bytes in memory, counting how often they're read.
class _Memory extends BackupBytes {
  _Memory(this.bytes);

  final Uint8List bytes;
  var reads = 0;

  @override
  Uint8List read() {
    reads++;
    return bytes;
  }
}

/// A photo whose file is gone.
class _Gone extends BackupBytes {
  @override
  Uint8List read() => File('/nonexistent/photo.jpg').readAsBytesSync();
}
