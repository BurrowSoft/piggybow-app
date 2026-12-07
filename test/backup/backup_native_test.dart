import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart' show AesGcm, SecretKey;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/backup/backup_file.dart';
import 'package:piggybow/backup/backup_flow.dart';
import 'package:piggybow/backup/backup_native.dart';
import 'package:piggybow/core/app_config.dart' show kBackupCryptoNative;
import 'package:piggybow/features/me/me_actions.dart' show sweepExports;
import 'package:share_plus/share_plus.dart' show XFile;

import '../helpers.dart';
import '../helpers/fake_native_backup.dart';

/// Feature 40, the backup file on iPhone: sealed and opened by the phone's
/// own cryptography (BackupCryptoCore.swift), the format Dart's. Here: what
/// the native path imports and which builds take it; Swift's names, bounds
/// and file handling, read from its files (there's no Mac here: CI's macOS
/// job runs Swift itself against the vectors); the AES-GCM vectors in Dart;
/// the version 2 fixture Swift opens; and every flow through test/'s
/// stand-in for the channel, its failures included.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');
  List<int> hex(String s) => [
    for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16),
  ];

  group('which builds take the native path, and what it carries', () {
    test('the native path imports nothing of Dart\'s own cryptography', () {
      for (final path in [
        'lib/backup/backup_format.dart',
        'lib/backup/backup_native.dart',
        'lib/backup/backup_snapshot.dart',
      ]) {
        final imports = RegExp(r"^(?:import|export) '([^']+)'", multiLine: true)
            .allMatches(read(path))
            .map((m) => m[1]!)
            .toList();
        expect(imports, isNotEmpty, reason: path);
        for (final i in imports) {
          expect(i, isNot(startsWith('package:cryptography/')), reason: '$path: $i');
          expect(i, isNot(endsWith('backup_crypto_dart.dart')), reason: '$path: $i');
          expect(i, isNot(endsWith('backup_file.dart')), reason: '$path: $i');
          expect(i, isNot(endsWith('backup_flow.dart')), reason: '$path: $i');
        }
      }
      // In lib/backup, Dart's AES-GCM and Argon2id are in one file only.
      for (final f in Directory('lib/backup').listSync().whereType<File>()) {
        final crypto = read(f.path).contains("import 'package:cryptography/");
        expect(crypto, f.path.endsWith('backup_crypto_dart.dart'), reason: f.path);
      }
    });

    test('BACKUP_CRYPTO=native picks the native hooks at compile time', () {
      expect(
        read('lib/core/app_config.dart'),
        contains(
          'const bool kBackupCryptoNative =\n'
          "    String.fromEnvironment('BACKUP_CRYPTO') == 'native';",
        ),
      );
      final flow = read('lib/backup/backup_flow.dart');
      expect(flow, contains('this.seal = kBackupCryptoNative ? sealNative : _sealInIsolate,'));
      expect(flow, contains('this.open = kBackupCryptoNative ? openNative : _openInIsolate,'));
      // Tests build without it: Dart's path, as Android.
      expect(kBackupCryptoNative, isFalse);
    });

    test('every iPhone build passes BACKUP_CRYPTO=native, and nothing Android '
        'builds from does', () {
      final codemagic = read('codemagic.yaml');
      expect('--dart-define=BACKUP_CRYPTO=native'.allMatches(codemagic), hasLength(3));
      expect(
        read('.github/workflows/ios-compile.yaml'),
        contains('--dart-define=BACKUP_CRYPTO=native'),
      );
      for (final f in Directory('.github/workflows').listSync().whereType<File>()) {
        if (f.path.endsWith('ios-compile.yaml')) continue;
        expect(read(f.path), isNot(contains('BACKUP_CRYPTO')), reason: f.path);
      }
      for (final f in Directory('env').listSync().whereType<File>()) {
        expect(read(f.path), isNot(contains('BACKUP_CRYPTO')), reason: f.path);
      }
      for (final f in Directory('android').listSync(recursive: true).whereType<File>()) {
        if (!RegExp(r'\.(gradle|kts|properties|kt|xml)$').hasMatch(f.path)) continue;
        expect(read(f.path), isNot(contains('BACKUP_CRYPTO')), reason: f.path);
      }
    });
  });

  group("Swift's side, read from its files", () {
    final channelSwift = read('ios/Runner/BackupChannel.swift');
    final core = read('ios/Runner/BackupCryptoCore.swift');

    test('the same channel, methods, arguments and answers as Dart', () {
      expect(channelSwift, contains('static let name = "$backupChannel"'));
      expect(channelSwift, contains('static let createWorkFile = "$createWorkFileMethod"'));
      expect(channelSwift, contains('static let sealFile = "$sealFileMethod"'));
      expect(channelSwift, contains('static let openFile = "$openFileMethod"'));
      expect(channelSwift, contains('static let openBackupFile = "$openBackupFileMethod"'));
      expect(channelSwift, contains('static let workFolderName = "backup-work"'));
      for (final name in ['password', 'salt', 'nonce', 'aad', 'iterations', 'inPath', 'outPath']) {
        expect(channelSwift, contains('args["$name"]'), reason: name);
      }
      expect(channelSwift, contains('case .wontOpen: return "$wontOpenCode"'));
      expect(channelSwift, contains('case .notABackup: return "$notABackupCode"'));
      // The picker's answers are PiggybowActivity.kt's.
      for (final key in ['"name"', '"path"', '"tooLarge"', '"notBackup"', '"unreadable"']) {
        expect(channelSwift, contains(key), reason: key);
      }
      expect(channelSwift, contains('args?["maxBytes"]'));
      expect(channelSwift, contains('args?["starts"]'));
    });

    test('the same bounds as Dart and Kotlin', () {
      String swiftInt(int n) =>
          n.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]}_');
      expect(core, contains('static let minIterations = ${swiftInt(pbkdf2MinIterations)}'));
      expect(core, contains('static let maxIterations = ${swiftInt(pbkdf2MaxIterations)}'));
      expect(core, contains('static let minSaltBytes = $backupSaltMinBytes'));
      expect(core, contains('static let maxSaltBytes = $backupSaltMaxBytes'));
      expect(core, contains('static let maxPasswordBytes = $backupPasswordMaxBytes'));
      expect(core, contains('static let tagBytes = $backupTagBytes'));
      expect(core, contains('static let nonceBytes = 12'));
    });

    test("the phone's own primitives, the password as bytes, and a failed "
        'status never a key', () {
      expect(core, contains('CCKeyDerivationPBKDF('));
      expect(core, contains('CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256)'));
      expect(core, contains('guard status == Int32(kCCSuccess) else { throw BackupCryptoError.kdf }'));
      expect(core, contains('AES.GCM.seal('));
      expect(core, contains('AES.GCM.open('));
      // Bytes from Dart, never a String turned back into bytes or normalized.
      expect(core, isNot(contains('String(data:')));
      expect(core, isNot(contains('precomposedStringWithCanonicalMapping')));
      // No JSON in the app's Swift (the format is Dart's).
      for (final swift in [core, channelSwift]) {
        expect(swift, isNot(contains('JSONSerialization')));
        expect(swift, isNot(contains('JSONDecoder')));
      }
      expect(core, isNot(contains('import Flutter')));
    });

    test('files: read, never mapped; written in place; the work folder '
        'protected and out of backups; only its files taken', () {
      for (final swift in [core, channelSwift]) {
        expect(swift, isNot(contains('alwaysMapped')));
        expect(swift, isNot(contains('mappedIfSafe')));
        expect(swift, isNot(contains('Data(contentsOf')));
      }
      expect(core, contains('try handle.readToEnd()'));
      expect(core, contains('try handle.truncate(atOffset: 0)'));
      expect(channelSwift, contains('[.protectionKey: FileProtectionType.complete]'));
      expect(channelSwift, contains('values.isExcludedFromBackup = true'));
      expect(channelSwift, contains('let input = BackupChannel.inWorkFolder(args["inPath"])'));
      expect(channelSwift, contains('let output = BackupChannel.inWorkFolder(args["outPath"])'));
      // The picker reads the file where it is, never a whole system copy.
      expect(channelSwift, contains('forOpeningContentTypes: [.item], asCopy: false'));
      expect(channelSwift, contains('picker.isModalInPresentation = true'));
      expect(channelSwift, contains('url.startAccessingSecurityScopedResource()'));
      expect(channelSwift, contains('url.stopAccessingSecurityScopedResource()'));
      // One at a time, off the main thread, answered on it.
      expect(channelSwift, contains('guard !busy else'));
      expect(channelSwift, contains('queue.async {'));
      expect(channelSwift, contains('DispatchQueue.main.async {'));
      // The folder Swift makes is the one swept at each start.
      expect(read('lib/features/me/me_actions.dart'), contains("'backup-work'"));
    });

    test('both files compiled into the app, and the channel registered', () {
      final pbx = read('ios/Runner.xcodeproj/project.pbxproj');
      for (final file in ['BackupCryptoCore.swift', 'BackupChannel.swift']) {
        expect(pbx, contains('/* $file in Sources */ = {isa = PBXBuildFile;'), reason: file);
        expect(pbx, contains('/* $file */ = {isa = PBXFileReference;'), reason: file);
        expect(
          RegExp('/\\* ${RegExp.escape(file)} in Sources \\*/,').allMatches(pbx),
          hasLength(1),
          reason: '$file in the Sources phase',
        );
      }
      expect(read('ios/Runner/AppDelegate.swift'), contains('BackupChannel.register(with:'));
    });
  });

  group('the vectors and the fixture', () {
    final vectors =
        (jsonDecode(read('test/contracts/aes_gcm_vectors.json')) as Map<String, Object?>)['vectors']!
            as List<Object?>;

    test("AES-256-GCM: Dart's agrees with every vector, the published ones "
        'first', () async {
      final all = vectors.cast<Map<String, Object?>>();
      expect(all.where((v) => '${v['name']}'.contains('(published)')), hasLength(4));
      expect(all.length, greaterThanOrEqualTo(10));
      final aes = AesGcm.with256bits();
      for (final v in all) {
        final box = await aes.encrypt(
          hex(v['plaintext_hex']! as String),
          secretKey: SecretKey(hex(v['key_hex']! as String)),
          nonce: hex(v['nonce_hex']! as String),
          aad: hex(v['aad_hex']! as String),
        );
        expect(box.cipherText, hex(v['ciphertext_hex']! as String), reason: '${v['name']}');
        expect(box.mac.bytes, hex(v['tag_hex']! as String), reason: '${v['name']}');
      }
    });

    test("the version 2 fixture the iPhone's test opens: Dart's sealing, "
        'byte for byte, from the vector at the rounds version 2 writes', () async {
      final v = (jsonDecode(read('test/contracts/pbkdf2_vectors.json')) as Map<String, Object?>)['vectors']!
          as List<Object?>;
      final vector = v.cast<Map<String, Object?>>().singleWhere(
        (x) => x['name'] == 'the rounds version 2 writes, the shortest salt',
      );
      expect(vector['password_text'], 'correct horse battery staple');
      final key = hex(vector['key_hex']! as String);
      final salt = Uint8List.fromList(hex(vector['salt_hex']! as String));
      final nonce = Uint8List.fromList(List<int>.generate(12, (i) => 0x10 + i));
      final journal = {'entries': 3, 'note': 'ข้าวมันไก่'};
      final text = await sealBackupV2(journal, key: key, salt: salt, nonce: nonce);
      final fixture = File('test/fixtures/backup/v2.piggybow');
      if (!fixture.existsSync()) {
        // Bootstrap, once: commit exactly what this prints.
        fail('Commit as test/fixtures/backup/v2.piggybow:\n$text');
      }
      final committed = fixture.readAsStringSync().trim();
      expect(text, committed);
      expect(await openBackup(committed, '', v2Key: key), journal);
    });
  });

  group('the flows, through the stand-in for the channel', () {
    late Directory dir;
    late FakeNativeBackup fake;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('pb_native');
      fake = FakeNativeBackup(Directory('${dir.path}/backup-work'))..install();
    });
    tearDown(() {
      fake.uninstall();
      dir.deleteSync(recursive: true);
    });

    const channel = FakeNativeBackup.channel;
    final journal = {'entries': 3, 'note': 'ข้าวมันไก่'};

    String path(String name) => '${dir.path}/$name';

    test('sealed and opened again: version 2 at 600,000 rounds, the header as '
        'the associated data, the password as its NFC bytes, nothing left', () async {
      await sealBackupNative(journal, 'café com pão', path('a.piggybow'), channel: channel);
      final text = File(path('a.piggybow')).readAsStringSync();
      final params = await peekBackupParams(path('a.piggybow'));
      expect((params.version, params.rounds, params.salt.length), (2, 600000, 16));
      expect(text, isNot(contains('ข้าวมันไก่')));
      final seal = fake.calls.singleWhere((c) => c.method == sealFileMethod);
      final args = (seal.arguments as Map<Object?, Object?>).cast<String, Object?>();
      expect(args.keys.toSet(), {'password', 'salt', 'iterations', 'nonce', 'aad', 'inPath', 'outPath'});
      expect(args['password'], backupPasswordBytes('café com pão'));
      expect(args['password'], isA<Uint8List>());
      expect(args['iterations'], pbkdf2Iterations);
      expect(utf8.decode(args['aad']! as List<int>), '${text.substring(0, text.indexOf(',"payload":"'))}}');
      expect(fake.left, isEmpty);
      expect(File(path('a.piggybow.part')).existsSync(), isFalse);

      expect(await openBackupNative(path('a.piggybow'), 'café com pão', channel: channel), journal);
      expect(fake.left, isEmpty);
    });

    test('a wrong password, or a changed file, won\'t open: one error for '
        'both, nothing left', () async {
      await sealBackupNative(journal, 'correct horse', path('a.piggybow'), channel: channel);
      await expectLater(
        openBackupNative(path('a.piggybow'), 'wrong horse', channel: channel),
        throwsA(isA<BackupWontOpen>()),
      );
      fake.afterSeal = (box) {
        final bytes = File(box).readAsBytesSync();
        bytes[0] ^= 1;
        File(box).writeAsBytesSync(bytes);
      };
      await sealBackupNative(journal, 'correct horse', path('b.piggybow'), channel: channel);
      await expectLater(
        openBackupNative(path('b.piggybow'), 'correct horse', channel: channel),
        throwsA(isA<BackupWontOpen>()),
      );
      expect(fake.left, isEmpty);
    });

    test('a version 1 file: the older-version message, before the phone is '
        'asked for anything', () async {
      File(path('v1.piggybow')).writeAsStringSync(
        await sealBackup(journal, 'correct horse', kdf: const BackupKdf(memoryKiB: 64, iterations: 1, parallelism: 1)),
      );
      await expectLater(
        openBackupNative(path('v1.piggybow'), 'correct horse', channel: channel),
        throwsA(isA<BackupOlderVersion>()),
      );
      expect(fake.calls, isEmpty);
    });

    test('a payload shorter than its tag: not a backup, checked before the '
        'phone opens anything', () async {
      await sealBackupNative(journal, 'correct horse', path('a.piggybow'), channel: channel);
      final m = jsonDecode(File(path('a.piggybow')).readAsStringSync()) as Map<String, Object?>;
      m['payload'] = base64.encode(List<int>.filled(15, 7));
      File(path('short.piggybow')).writeAsStringSync(jsonEncode(m));
      fake.calls.clear();
      await expectLater(
        openBackupNative(path('short.piggybow'), 'correct horse', channel: channel),
        throwsA(isA<NotABackup>()),
      );
      expect(fake.calls.where((c) => c.method == openFileMethod), isEmpty);
      expect(fake.left, isEmpty);
    });

    test('a failure while the file is written: nothing at its path, no part '
        'file, no work file, and nothing shared', () async {
      for (final (what, change) in <(String, void Function(String))>[
        ('the sealed bytes missing', (box) => File(box).deleteSync()),
        ('the sealed bytes empty', (box) => File(box).writeAsBytesSync(const [])),
      ]) {
        fake.afterSeal = change;
        await expectLater(
          sealBackupNative(journal, 'correct horse', path('a.piggybow'), channel: channel),
          throwsA(anything),
          reason: what,
        );
        expect(File(path('a.piggybow')).existsSync(), isFalse, reason: what);
        expect(File(path('a.piggybow.part')).existsSync(), isFalse, reason: what);
        expect(fake.left, isEmpty, reason: what);
      }
      // The part file written whole, then the rename refused (a folder holds
      // the name): what was there stays, and the part file goes.
      fake.afterSeal = null;
      Directory(path('a.piggybow')).createSync();
      File(path('a.piggybow/kept')).writeAsStringSync('kept');
      await expectLater(
        sealBackupNative(journal, 'correct horse', path('a.piggybow'), channel: channel),
        throwsA(isA<FileSystemException>()),
      );
      expect(File(path('a.piggybow/kept')).readAsStringSync(), 'kept');
      expect(File(path('a.piggybow.part')).existsSync(), isFalse);
      expect(fake.left, isEmpty);
    });

    test("opening turns each photo into its bytes off the UI's isolate, as "
        "Dart's path does", () async {
      await sealBackupNative(
        {
          'journal': {
            'photos': [
              {'id': 'p', 'jpeg': base64.encode([1, 2, 3])},
            ],
          },
        },
        'correct horse',
        path('photos.piggybow'),
        channel: channel,
      );
      final opened = (await openBackupNative(path('photos.piggybow'), 'correct horse', channel: channel))!
          as Map<String, Object?>;
      final photo = ((opened['journal']! as Map<String, Object?>)['photos']! as List<Object?>).single!
          as Map<String, Object?>;
      expect(photo['jpeg'], isA<Uint8List>());
      expect(photo['jpeg'], [1, 2, 3]);
      expect(fake.left, isEmpty);
    });

    testWidgets('through backUpToFile on the native hooks: a failure shares '
        'nothing, and the next start sweeps the folders clean', (tester) async {
      final app = TestApp();
      await tester.runAsync(app.openJournal);
      await app.pump(tester);
      fake.afterSeal = (box) => File(box).writeAsBytesSync(const []);
      var shared = 0;
      final hooks = BackupHooks(
        seal: sealNative,
        open: openNative,
        cache: () async => dir,
        share: (XFile file) async {
          shared++;
          return true;
        },
      );
      final failed = await tester.runAsync(
        () => backUpToFile(app.services, app.session, 'correct horse', hooks: hooks)
            .then<Object?>((_) => null, onError: (Object e) => e),
      );
      expect(failed, isNotNull);
      expect(shared, 0);
      expect(Directory('${dir.path}/export').listSync(), isEmpty);
      // Something left behind (a crash halfway) goes at the next start.
      File('${dir.path}/backup-work/left')
        ..createSync(recursive: true)
        ..writeAsStringSync('plain');
      await tester.runAsync(() => sweepExports(cache: () async => dir));
      expect(Directory('${dir.path}/backup-work').existsSync(), isFalse);
      expect(Directory('${dir.path}/export').existsSync(), isFalse);
    });

    test("the phone's failures as the app's: wont-open, not-a-backup, and "
        'anything else as it came, nothing left', () async {
      await sealBackupNative(journal, 'correct horse', path('a.piggybow'), channel: channel);
      for (final (code, matcher) in [
        (wontOpenCode, isA<BackupWontOpen>()),
        (notABackupCode, isA<NotABackup>()),
        ('io', isA<PlatformException>().having((e) => e.code, 'code', 'io')),
        ('kdf', isA<PlatformException>().having((e) => e.code, 'code', 'kdf')),
      ]) {
        fake
          ..failMethod = openFileMethod
          ..failCode = code;
        await expectLater(
          openBackupNative(path('a.piggybow'), 'correct horse', channel: channel),
          throwsA(matcher),
          reason: code,
        );
        expect(fake.left, isEmpty, reason: code);
      }
      fake
        ..failMethod = sealFileMethod
        ..failCode = 'io';
      await expectLater(
        sealBackupNative(journal, 'correct horse', path('b.piggybow'), channel: channel),
        throwsA(isA<PlatformException>()),
      );
      expect(File(path('b.piggybow')).existsSync(), isFalse);
      expect(fake.left, isEmpty);
    });

    test('no phone at the other end: no backup, no restore, and nothing '
        "made in Dart instead (the flow's own native hooks)", () async {
      await sealNative(journal, 'correct horse', path('a.piggybow'));
      expect(await openNative(path('a.piggybow'), 'correct horse'), journal);
      // A phone that would make Dart's path a key, without the native
      // methods: Dart's own encryption could seal and open here, and must
      // not be asked to.
      fake
        ..calls.clear()
        ..keyOnly = true;
      await expectLater(
        sealNative(journal, 'correct horse', path('b.piggybow')),
        throwsA(isA<MissingPluginException>()),
      );
      expect(File(path('b.piggybow')).existsSync(), isFalse);
      expect(File(path('b.piggybow.part')).existsSync(), isFalse);
      await expectLater(
        openNative(path('a.piggybow'), 'correct horse'),
        throwsA(isA<MissingPluginException>()),
      );
      expect(fake.calls.where((c) => c.method == pbkdf2Method), isEmpty);
      // And no phone at all.
      fake.uninstall();
      await expectLater(
        sealNative(journal, 'correct horse', path('c.piggybow')),
        throwsA(isA<MissingPluginException>()),
      );
      expect(File(path('c.piggybow')).existsSync(), isFalse);
      await expectLater(
        openNative(path('a.piggybow'), 'correct horse'),
        throwsA(isA<MissingPluginException>()),
      );
    });

    test('bounds before the phone: a password past 4,096 bytes never seals, '
        'and never opens a version 2 file', () async {
      final long = 'a' * (backupPasswordMaxBytes + 1);
      await expectLater(
        sealBackupNative(journal, long, path('a.piggybow'), channel: channel),
        throwsArgumentError,
      );
      await sealBackupNative(journal, 'correct horse', path('b.piggybow'), channel: channel);
      fake.calls.clear();
      await expectLater(
        openBackupNative(path('b.piggybow'), long, channel: channel),
        throwsA(isA<BackupWontOpen>()),
      );
      expect(fake.calls, isEmpty);
    });
  });
}
