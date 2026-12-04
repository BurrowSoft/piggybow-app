import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/backup/backup_file.dart';

/// Backup format version 2 (feature 40): its header, its bounds and its
/// strictness, checked before any key is made. The key here is a fixed 32
/// bytes: the phone makes the real one (backup_pbkdf2_test.dart).
void main() {
  final key = List<int>.generate(32, (i) => i);
  final salt = Uint8List.fromList(List<int>.generate(16, (i) => 0xA0 + i));
  final nonce = Uint8List.fromList(List<int>.generate(12, (i) => 0x10 + i));
  final journal = {'entries': 3, 'note': 'ข้าวมันไก่'};

  Future<String> sealed() => sealBackupV2(journal, key: key, salt: salt, nonce: nonce);

  /// [text] with its header changed by [edit] (the payload kept).
  String edited(String text, void Function(Map<String, dynamic> m) edit) {
    final m = jsonDecode(text) as Map<String, dynamic>;
    edit(m);
    return jsonEncode(m);
  }

  test('what it writes: version 2, PBKDF2 at 600,000 rounds, in this order', () async {
    final text = await sealed();
    expect(
      text,
      startsWith(
        '{"format":"piggybow-backup","version":2,'
        '"kdf":{"name":"pbkdf2-hmac-sha256","iterations":600000,"salt":"${base64.encode(salt)}"},'
        '"cipher":{"name":"aes-256-gcm","nonce":"${base64.encode(nonce)}"},"payload":"',
      ),
    );
    expect(backupVersion, 2);
    expect(pbkdf2Iterations, 600000);
  });

  test('opens with its key; without the phone\'s key it never opens', () async {
    expect(await openBackup(await sealed(), 'ignored', v2Key: key), journal);
    await expectLater(openBackup(await sealed(), 'ignored'), throwsStateError);
    final wrong = [...key]..[0] ^= 1;
    await expectLater(openBackup(await sealed(), 'x', v2Key: wrong), throwsA(isA<BackupWontOpen>()));
  });

  test('its header is the associated data: a changed header fails as a wrong key does', () async {
    final text = await sealed();
    for (final (what, edit) in <(String, void Function(Map<String, dynamic>))>[
      ('rounds raised within the bounds', (m) => (m['kdf'] as Map)['iterations'] = 600001),
      ('another salt', (m) => (m['kdf'] as Map)['salt'] = base64.encode(List<int>.filled(16, 1))),
      ('another nonce', (m) => (m['cipher'] as Map)['nonce'] = base64.encode(List<int>.filled(12, 1))),
    ]) {
      await expectLater(openBackup(edited(text, edit), 'x', v2Key: key), throwsA(isA<BackupWontOpen>()), reason: what);
    }
  });

  group('the bounds, before any key', () {
    late Directory temp;
    setUp(() => temp = Directory.systemTemp.createTempSync('pb_v2_bounds'));
    tearDown(() => temp.deleteSync(recursive: true));

    Future<BackupParams> peek(String text) async {
      final f = File('${temp.path}/f-${text.hashCode}.piggybow')..writeAsStringSync(text);
      return peekBackupParams(f.path);
    }

    test('one step outside is not a backup; the bounds themselves are', () async {
      final text = await sealed();
      for (final (what, edit) in <(String, void Function(Map<String, dynamic>))>[
        ('599,999 rounds', (m) => (m['kdf'] as Map)['iterations'] = 599999),
        ('2,000,001 rounds', (m) => (m['kdf'] as Map)['iterations'] = 2000001),
        ('a 15-byte salt', (m) => (m['kdf'] as Map)['salt'] = base64.encode(Uint8List(15))),
        ('a 65-byte salt', (m) => (m['kdf'] as Map)['salt'] = base64.encode(Uint8List(65))),
        ('an 11-byte nonce', (m) => (m['cipher'] as Map)['nonce'] = base64.encode(Uint8List(11))),
        ('rounds as text', (m) => (m['kdf'] as Map)['iterations'] = '600000'),
        ('rounds not whole', (m) => (m['kdf'] as Map)['iterations'] = 600000.5),
      ]) {
        await expectLater(peek(edited(text, edit)), throwsA(isA<NotABackup>()), reason: what);
        await expectLater(openBackup(edited(text, edit), 'x', v2Key: key), throwsA(isA<NotABackup>()), reason: what);
      }
      for (final (what, edit, rounds, saltBytes) in <(String, void Function(Map<String, dynamic>), int, int)>[
        ('600,000 rounds', (m) => (m['kdf'] as Map)['iterations'] = 600000, 600000, 16),
        ('2,000,000 rounds', (m) => (m['kdf'] as Map)['iterations'] = 2000000, 2000000, 16),
        ('a 16-byte salt', (m) => (m['kdf'] as Map)['salt'] = base64.encode(Uint8List(16)), 600000, 16),
        ('a 64-byte salt', (m) => (m['kdf'] as Map)['salt'] = base64.encode(Uint8List(64)), 600000, 64),
      ]) {
        final params = await peek(edited(text, edit));
        expect((params.version, params.rounds, params.salt.length), (2, rounds, saltBytes), reason: what);
      }
    });
  });

  test('strict: exactly the keys version 2 writes, its own KDF, standard base64', () async {
    final text = await sealed();
    for (final (what, edit) in <(String, void Function(Map<String, dynamic>))>[
      ('a key more at the top', (m) => m['extra'] = 1),
      ('a key more in kdf', (m) => (m['kdf'] as Map)['memoryKiB'] = 19456),
      ('a key more in cipher', (m) => (m['cipher'] as Map)['tag'] = 'x'),
      ('a key missing from kdf', (m) => (m['kdf'] as Map).remove('iterations')),
      ("version 1's KDF in a version 2 file", (m) => (m['kdf'] as Map)['name'] = 'argon2id'),
      ('another KDF', (m) => (m['kdf'] as Map)['name'] = 'pbkdf2-hmac-sha1'),
      ('another cipher', (m) => (m['cipher'] as Map)['name'] = 'aes-128-gcm'),
      ('a URL-safe salt', (m) => (m['kdf'] as Map)['salt'] = base64Url.encode(List<int>.filled(16, 0xFB))),
      ('an unpadded salt', (m) => (m['kdf'] as Map)['salt'] = base64.encode(Uint8List(17)).replaceAll('=', '')),
    ]) {
      await expectLater(openBackup(edited(text, edit), 'x', v2Key: key), throwsA(isA<NotABackup>()), reason: what);
    }
    // And a version 1 file naming version 2's KDF.
    final v1 = await sealBackup({'a': 1}, 'pw', kdf: const BackupKdf(memoryKiB: 64, iterations: 1, parallelism: 1));
    await expectLater(
      openBackup(edited(v1, (m) => (m['kdf'] as Map)['name'] = 'pbkdf2-hmac-sha256'), 'pw'),
      throwsA(isA<NotABackup>()),
    );
  });

  test('a newer version than 2: update the app first', () async {
    await expectLater(
      openBackup(edited(await sealed(), (m) => m['version'] = backupVersion + 1), 'x', v2Key: key),
      throwsA(isA<BackupTooNew>()),
    );
  });
}
