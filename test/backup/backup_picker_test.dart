import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart' show Sha256;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/backup/backup_file.dart';
import 'package:piggybow/backup/backup_flow.dart';
import 'package:piggybow/features/me/me_actions.dart' show sweepExports;

/// Feature 21's way in and out of the phone: PiggybowActivity's own document
/// picker (the size checked first, never more than the cap copied, the copy
/// only in the app's own cache, 64 KB at a time, and deleted after), and the
/// real hooks, sealing and opening off the UI's isolate, by the file's path.
/// On a phone the picker is a tester row: a backup, and a 1 GB video (no
/// crash, "isn't a backup"), with the cache empty after.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(backupChannel);
  MethodCall? asked;
  Object? answer;
  late Directory cache;

  setUp(() {
    asked = null;
    answer = null;
    cache = Directory.systemTemp.createTempSync('backup_picker');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          // The phone's key for the real hooks: a test-only stand-in from the
          // bytes nativePbkdf2 hands over (backup_pbkdf2_test.dart checks the
          // real one), so another password gives another key.
          if (call.method == pbkdf2Method) {
            final a = call.arguments as Map<Object?, Object?>;
            final hash = await Sha256().hash([
              ...a['password']! as List<int>,
              0,
              ...a['salt']! as List<int>,
              0,
              ...utf8.encode('${a['iterations']}'),
            ]);
            return Uint8List.fromList(hash.bytes);
          }
          asked = call;
          return answer;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    cache.deleteSync(recursive: true);
  });

  var copies = 0;

  /// A copy as PiggybowActivity leaves one: [bytes] in the cache's restore folder.
  String copyOf(List<int> bytes) {
    final file = File('${cache.path}/restore/picked-${++copies}.piggybow')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes);
    return file.path;
  }

  const starts = '{"format":"piggybow-backup"';

  group('the picker (PiggybowActivity)', () {
    test("asks for at most the cap, and gives the picked file's name and "
        'its copy', () async {
      final path = copyOf(utf8.encode('$starts,"version":1} ข้าว'));
      answer = {'name': 'piggybow-backup-2026-09-30.piggybow', 'path': path};
      final picked = await pickBackupFile();
      expect(asked!.method, openBackupFileMethod);
      expect(asked!.arguments, {'maxBytes': backupMaxBytes, 'starts': starts});
      expect(picked!.name, 'piggybow-backup-2026-09-30.piggybow');
      expect(picked.path, path);
      expect(File(path).existsSync(), isTrue, reason: 'kept until restored');
      await discardPicked(path);
      expect(File(path).existsSync(), isFalse);
    });

    test('nothing picked: null, nothing said', () async {
      answer = null;
      expect(await pickBackupFile(), isNull);
    });

    // PiggybowActivity says "too large" by the file's SIZE before copying, and
    // while copying when the size is unknown (null or -1): it never copies
    // more than the cap + 1 bytes. Either way, not a backup.
    for (final (what, picked) in <(String, Map<String, Object?>)>[
      ('larger by its size', {'name': 'video.mp4', 'tooLarge': true}),
      ('an unknown size, larger while copying', {'name': 'stream', 'tooLarge': true}),
      ('unreadable', {'name': 'gone.piggybow', 'unreadable': true}),
      // PiggybowActivity stopped copying: its first bytes weren't a backup's.
      ('starting otherwise, copied no further', {'name': 'notes.txt', 'notBackup': true}),
    ]) {
      test('$what: not a backup', () async {
        answer = picked;
        await expectLater(pickBackupFile(), throwsA(isA<NotABackup>()));
      });
    }

    // And the same checks here, on the copy, which is then deleted.
    for (final (what, bytes) in <(String, List<int>)>[
      ('not text', [...utf8.encode(starts), 0xff, 0xfe, 0xfd, 0x00]),
      ('more bytes than the cap, whatever was said', Uint8List(backupMaxBytes + 1)..setAll(0, utf8.encode(starts))),
      ('bytes that start otherwise', utf8.encode('{"version":1,"format":"piggybow-backup"}')),
      ('shorter than a backup starts', utf8.encode('{"format"')),
    ]) {
      test('a copy $what: not a backup, and the copy deleted', () async {
        final path = copyOf(bytes);
        answer = {'name': 'x', 'path': path};
        await expectLater(pickBackupFile(), throwsA(isA<NotABackup>()));
        expect(File(path).existsSync(), isFalse);
      });
    }

    test("a copy that isn't there: not a backup", () async {
      answer = {'name': 'x', 'path': '${cache.path}/restore/none.piggybow'};
      await expectLater(pickBackupFile(), throwsA(isA<NotABackup>()));
    });

    test('PiggybowActivity: the same names, the size first, the cap while '
        'copying, 64 KB at a time, into its own cache folder only', () {
      final kotlin = File(
        'android/app/src/main/kotlin/com/burrowsoft/piggybow/PiggybowActivity.kt',
      ).readAsStringSync();
      expect(kotlin, contains('BACKUP_CHANNEL = "$backupChannel"'));
      expect(kotlin, contains('OPEN_BACKUP_FILE = "$openBackupFileMethod"'));
      expect(kotlin, contains('OpenableColumns.SIZE'));
      expect(kotlin, contains('if (known != null && known > limit)'));
      // An unknown size is never taken as small: the cap holds while copying.
      expect(
        kotlin,
        contains(
          'if (total > limit) return mapOf("name" to name, "tooLarge" to true)',
        ),
      );
      // The first bytes checked as soon as they're in: a file that starts
      // otherwise, or is shorter, is copied no further.
      expect(
        kotlin,
        contains('pickStarts = (call.argument<String>("starts") ?: "").toByteArray(Charsets.UTF_8)'),
      );
      expect(
        kotlin,
        contains('if (!head.contentEquals(starts)) return mapOf("name" to name, "notBackup" to true)'),
      );
      expect(kotlin, contains('if (headRead < head.size) return mapOf("name" to name, "notBackup" to true)'));
      // The copy: in the app's own cache, the folder the start's sweep
      // empties, its own name each pick, 64 KB at a time, and gone unless
      // it's whole.
      expect(kotlin, contains('RESTORE_FOLDER = "restore"'));
      expect(kotlin, contains('val folder = File(cacheDir, RESTORE_FOLDER)'));
      expect(kotlin, contains('File.createTempFile("picked-", ".piggybow", folder)'));
      expect(kotlin, contains('val buffer = ByteArray(64 * 1024)'));
      expect(kotlin, contains('if (!whole) copy.delete()'));
      expect(kotlin, contains('return mapOf("name" to name, "path" to copy.absolutePath)'));
      // Never whole in memory, never anywhere else.
      for (final never in ['ByteArrayOutputStream', 'toByteArray()', 'externalCacheDir', 'getExternal', 'copyTo(']) {
        expect(kotlin, isNot(contains(never)), reason: never);
      }
    });

    test('a copy left behind goes at the next start', () async {
      copyOf(utf8.encode(starts));
      await sweepExports(cache: () async => cache);
      expect(Directory('${cache.path}/restore').existsSync(), isFalse);
    });

    test('no plugin that copies a picked file: file_selector is gone', () {
      expect(
        File('pubspec.yaml').readAsStringSync(),
        isNot(contains('file_selector')),
      );
      expect(
        File('pubspec.lock').readAsStringSync(),
        isNot(contains('file_selector')),
      );
    });
  });

  group("the real hooks, off the UI's isolate", () {
    test("a round trip by the file's path, and a wrong password won't open", () async {
      const hooks = BackupHooks();
      final path = '${cache.path}/out.piggybow';
      await hooks.seal({'note': 'ข้าวมันไก่'}, 'correct horse', path);
      expect(await hooks.open(path, 'correct horse'), {'note': 'ข้าวมันไก่'});
      await expectLater(
        hooks.open(path, 'wrong horse'),
        throwsA(isA<BackupWontOpen>()),
      );
    });

    test("opening off the UI's isolate turns each photo into its bytes there", () async {
      const hooks = BackupHooks();
      final path = '${cache.path}/photos.piggybow';
      await hooks.seal(
        {
          'journal': {
            'photos': [
              {'id': 'p', 'jpeg': base64.encode([1, 2, 3])},
            ],
          },
        },
        'correct horse',
        path,
      );
      final opened = (await hooks.open(path, 'correct horse'))! as Map<String, Object?>;
      final photo = ((opened['journal']! as Map<String, Object?>)['photos']! as List<Object?>).single! as Map<String, Object?>;
      expect(photo['jpeg'], isA<Uint8List>());
      expect(photo['jpeg'], [1, 2, 3]);
    });
  });
}
