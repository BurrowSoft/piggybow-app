import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart' show Sha256;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/backup/backup_file.dart';
import 'package:piggybow/backup/backup_flow.dart';
import 'package:piggybow/core/app_lock.dart' show pbkdf2;

/// Backup format v2's key (feature 40): PBKDF2-HMAC-SHA256 made by the phone
/// itself, never by Dart, from the password's NFC bytes. The vectors are
/// test/contracts/pbkdf2_vectors.json, made by a third implementation
/// (tool/pbkdf2_vectors.mjs: Node.js, OpenSSL); Kotlin's own test reads
/// the same file. Here: the bytes Dart hands over, the call's shape and
/// bounds, Kotlin's names, and that no Dart KDF stands in when the phone's
/// fails.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final vectors =
      (jsonDecode(File('test/contracts/pbkdf2_vectors.json').readAsStringSync())
              as Map<String, Object?>)['vectors']!
          as List<Object?>;
  List<int> hex(String s) => [
    for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16),
  ];
  String toHex(List<int> b) => [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();

  group('the vectors', () {
    test('at least five, from the third implementation', () {
      expect(vectors.length, greaterThanOrEqualTo(5));
      for (final v in vectors.cast<Map<String, Object?>>()) {
        expect((v['key_hex']! as String).length, 64, reason: '${v['name']}');
      }
    });

    test("the password's bytes are its NFC text in UTF-8, as the vectors were made (one given in NFD)", () {
      var nfd = 0;
      for (final v in vectors.cast<Map<String, Object?>>()) {
        final text = v['password_text']! as String;
        if (text.contains('́') || text.contains('̃')) nfd++;
        expect(toHex(backupPasswordBytes(text)), v['password_nfc_utf8_hex'], reason: '${v['name']}');
      }
      expect(nfd, greaterThanOrEqualTo(1), reason: 'a vector given in NFD');
    });

    test("the app lock's PBKDF2 agrees with them (a second check; Kotlin's test checks every one)", () {
      for (final v in vectors.cast<Map<String, Object?>>()) {
        final rounds = v['iterations']! as int;
        // 2,000,000 rounds of Dart in a test is minutes: Kotlin's test has it.
        if (rounds > pbkdf2Iterations) continue;
        final key = pbkdf2(hex(v['password_nfc_utf8_hex']! as String), hex(v['salt_hex']! as String), rounds);
        expect(toHex(key), v['key_hex'], reason: '${v['name']}');
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  group("the phone's KDF (nativePbkdf2)", () {
    const channel = MethodChannel(backupChannel);
    final calls = <MethodCall>[];
    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return Uint8List(32);
      });
    });
    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

    test('asks for exactly the bytes, the salt and the rounds, and takes 32 bytes back', () async {
      final key = await nativePbkdf2(backupPasswordBytes('correct horse battery'), Uint8List(16), pbkdf2Iterations);
      expect(key, hasLength(32));
      expect(calls.single.method, pbkdf2Method);
      final args = calls.single.arguments as Map<Object?, Object?>;
      expect(args.keys.toSet(), {'password', 'salt', 'iterations'});
      expect(args['password'], isA<Uint8List>());
      expect(args['password'], utf8.encode('correct horse battery'));
      expect(args['salt'], isA<Uint8List>());
      expect(args['iterations'], pbkdf2Iterations);
    });

    test('its bounds, before any call: one step outside refused, the bounds themselves taken', () async {
      final pw = [0x61];
      final salt = Uint8List(16);
      for (final (what, password, s, rounds) in [
        ('599,999 rounds', pw, salt, 599999),
        ('2,000,001 rounds', pw, salt, 2000001),
        ('a 15-byte salt', pw, Uint8List(15), 600000),
        ('a 65-byte salt', pw, Uint8List(65), 600000),
        ('an empty password', <int>[], salt, 600000),
        ('a 4,097-byte password', List.filled(4097, 0x61), salt, 600000),
      ]) {
        await expectLater(nativePbkdf2(password, s, rounds), throwsArgumentError, reason: what);
      }
      expect(calls, isEmpty, reason: 'no key asked for outside the bounds');
      for (final (what, password, s, rounds) in [
        ('600,000 rounds', pw, salt, 600000),
        ('2,000,000 rounds', pw, salt, 2000000),
        ('a 16-byte salt', pw, Uint8List(16), 600000),
        ('a 64-byte salt', pw, Uint8List(64), 600000),
        ('a 1-byte password', pw, salt, 600000),
        ('a 4,096-byte password', List.filled(4096, 0x61), salt, 600000),
      ]) {
        expect(await nativePbkdf2(password, s, rounds), hasLength(32), reason: what);
      }
      expect(calls, hasLength(6));
    });

    test("Kotlin's side: the same method, argument names and bounds", () {
      final activity = File('android/app/src/main/kotlin/com/burrowsoft/piggybow/PiggybowActivity.kt').readAsStringSync();
      final key = File('android/app/src/main/kotlin/com/burrowsoft/piggybow/BackupKey.kt').readAsStringSync();
      expect(activity, contains('PBKDF2_SHA256 = "$pbkdf2Method"'));
      for (final name in ['password', 'salt', 'iterations']) {
        expect(activity, contains('call.argument<'), reason: name);
        expect(activity, contains('("$name")'), reason: name);
      }
      expect(key, contains('MIN_ITERATIONS = ${_kotlin(pbkdf2MinIterations)}'));
      expect(key, contains('MAX_ITERATIONS = ${_kotlin(pbkdf2MaxIterations)}'));
      expect(key, contains('MIN_SALT_BYTES = $backupSaltMinBytes'));
      expect(key, contains('MAX_SALT_BYTES = $backupSaltMaxBytes'));
      expect(key, contains('MAX_PASSWORD_BYTES = $backupPasswordMaxBytes'));
      // Bytes, never text: its own HMAC over its own SHA-256 (two
      // compressions a round, nothing through the platform's provider),
      // never PBEKeySpec. The platform's Mac and MessageDigest stay in the
      // unit test, as its references.
      for (final platform in ['PBEKeySpec', 'SecretKeyFactory', 'Mac.getInstance', 'javax.crypto', 'MessageDigest']) {
        expect(key, isNot(contains(platform)), reason: platform);
      }
      expect(key, contains('object Sha256'));
      expect(key, contains('0x428a2f98'));
      expect(key, contains('0xc67178f2'));
      expect(key, contains('require(length == KEY_BYTES)'));
    });
  });

  group('no Dart KDF stands in', () {
    late Directory temp;
    setUp(() => temp = Directory.systemTemp.createTempSync('pb_v2'));
    tearDown(() => temp.deleteSync(recursive: true));

    Future<List<int>> fails(List<int> p, List<int> s, int c) async =>
        throw PlatformException(code: 'kdf', message: "the key wasn't made");
    Future<List<int>> missing(List<int> p, List<int> s, int c) async => throw MissingPluginException();

    test("the phone's KDF failing fails the backup, with nothing made in Dart and no file left", () async {
      for (final (what, kdf) in [('the key not made', fails), ('no KDF on this side', missing)]) {
        final path = '${temp.path}/backup.piggybow';
        await expectLater(sealBackupNow({'a': 1}, 'correct horse battery', path, pbkdf2: kdf), throwsA(anything), reason: what);
        expect(File(path).existsSync(), isFalse, reason: what);
      }
      // The default is the phone's own: here, with nothing on the channel's
      // other end, a MissingPluginException, never a Dart key.
      await expectLater(
        sealBackupNow({'a': 1}, 'correct horse battery', '${temp.path}/default.piggybow'),
        throwsA(isA<MissingPluginException>()),
      );
      expect(File('${temp.path}/default.piggybow').existsSync(), isFalse);
    });

    test("opening a version 2 file with the phone's KDF failing fails, never with a key Dart made", () async {
      final path = '${temp.path}/v2.piggybow';
      await sealBackupNow({'a': 1}, 'correct horse battery', path, pbkdf2: standIn);
      for (final (what, kdf) in [('the key not made', fails), ('no KDF on this side', missing)]) {
        final outcome = await openBackupNow(path, 'correct horse battery', pbkdf2: kdf).then<Object>((v) => v!, onError: (Object e) => e);
        expect(outcome, anyOf(isA<PlatformException>(), isA<MissingPluginException>()), reason: what);
      }
    });

    test('lib makes no version 2 key in Dart: no PBKDF2 of its own, no stand-in', () {
      for (final f in Directory('lib/backup').listSync().whereType<File>()) {
        final code = f.readAsStringSync();
        expect(code, isNot(contains('app_lock.dart')), reason: f.path);
        // package:cryptography's PBKDF2 (not nativePbkdf2, not the typedef).
        expect(RegExp(r'(^|[^A-Za-z_])Pbkdf2\(').hasMatch(code), isFalse, reason: f.path);
        expect(code, isNot(contains('Hmac')), reason: f.path);
        expect(code, isNot(contains('standIn')), reason: f.path);
      }
      final flow = File('lib/backup/backup_flow.dart').readAsStringSync();
      expect(flow, contains('Pbkdf2 pbkdf2 = nativePbkdf2,'));
    });
  });

  group('older backups made with 8 or 9 characters still open', () {
    late Directory temp;
    setUp(() => temp = Directory.systemTemp.createTempSync('pb_short'));
    tearDown(() => temp.deleteSync(recursive: true));

    test('version 1 and version 2, with 8 and 9 characters, while a new backup needs 10', () async {
      expect(backupMinPassword, 10);
      for (final password in ['abcdefgh', 'abcdefghi']) {
        final v1 = '${temp.path}/v1-${password.length}.piggybow';
        File(v1).writeAsStringSync(
          await sealBackup(
            {'kept': password.length},
            password,
            kdf: const BackupKdf(memoryKiB: 64, iterations: 1, parallelism: 1),
          ),
        );
        expect(await openBackupNow(v1, password, pbkdf2: standIn), {'kept': password.length}, reason: 'v1, $password');
        final v2 = '${temp.path}/v2-${password.length}.piggybow';
        await sealBackupNow({'kept': password.length}, password, v2, pbkdf2: standIn);
        expect(await openBackupNow(v2, password, pbkdf2: standIn), {'kept': password.length}, reason: 'v2, $password');
      }
    });
  });
}

/// A Kotlin int as BackupKey.kt writes it: 600_000.
String _kotlin(int n) => n.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]}_');

/// A fast stand-in for the phone's KDF, here in test/ only (never in lib):
/// SHA-256 of the password, the salt and the rounds. The vectors check the
/// real one; this lets the flows run in a test without 600,000 rounds.
Future<List<int>> standIn(List<int> password, List<int> salt, int iterations) async =>
    (await Sha256().hash([...password, 0, ...salt, 0, ...utf8.encode('$iterations')])).bytes;
