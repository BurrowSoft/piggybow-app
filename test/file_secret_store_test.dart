import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_lock.dart' show SecretUnavailable;
import 'package:piggybow/core/file_secret_store.dart';

/// iPhone: the lock's and pig tips' secrets as files in the
/// app's own folder, so an uninstall erases them (an iPhone's keychain
/// keeps its items). Each file gets its Data Protection class, read back,
/// before it's renamed into place, and before the secret is in it; the
/// folder is kept out of every backup. A file that's there but can't be
/// read is "unavailable", never "none".
void main() {
  late Directory dir;
  late List<String> calls;
  String? readBack;
  var excluded = true;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('file_secret_store_test');
    calls = [];
    readBack = null;
    excluded = true;
  });
  tearDown(() async {
    if (dir.existsSync()) {
      Process.runSync('chmod', ['-R', 'u+rwX', dir.path]);
      await dir.delete(recursive: true);
    }
  });

  Directory folder() => Directory('${dir.path}/secrets/lock');

  String short(String path) => path.replaceFirst(dir.path, '');

  /// The store, with the platform's two calls recorded: what each was
  /// asked, and (for the class) the file as it was then.
  FileSecretStore store([FileProtection protection = FileProtection.complete]) => FileSecretStore(
    () async => folder(),
    protection: protection,
    exclude: (path) async {
      calls.add('exclude ${short(path)}');
      return excluded;
    },
    protect: (path, wanted) async {
      final file = File(path);
      final placed = File(path.replaceFirst(RegExp(r'\.part$'), ''));
      calls.add(
        'protect ${short(path)} $wanted, '
        '${file.existsSync() ? '${file.lengthSync()} bytes' : 'missing'}, '
        '${placed.existsSync() ? 'in place' : 'not in place'}',
      );
      return readBack ?? wanted;
    },
  );

  List<String> names() =>
      folder().existsSync() ? ([for (final f in folder().listSync()) f.uri.pathSegments.last]..sort()) : const [];

  test('a secret is kept in its own file and read back whole, with nothing left beside it', () async {
    final s = store();
    await s.write('app_lock.hash', 'v2:salt:hash');
    expect(await s.read('app_lock.hash'), 'v2:salt:hash');
    expect(names(), ['app_lock.hash']);
  });

  test('the folder is kept out of the backup, and each file gets its class, empty, before it is in place', () async {
    await store().write('app_lock.hash', 'v2:salt:hash');
    expect(calls, [
      'exclude /secrets/lock',
      'protect /secrets/lock/app_lock.hash.part complete, 0 bytes, not in place',
    ]);
    calls.clear();
    await store(FileProtection.completeUntilFirstUserAuthentication).write('pig_tips_session', '{}');
    expect(calls.last, 'protect /secrets/lock/pig_tips_session.part completeUntilFirstUserAuthentication, 0 bytes, not in place');
  });

  test('the class read back is not the one asked: nothing is written, nothing is in place', () async {
    for (final answer in ['none', 'completeUntilFirstUserAuthentication', '']) {
      readBack = answer;
      await expectLater(store().write('app_lock.hash', 'v2:salt:hash'), throwsA(isA<FileSystemException>()), reason: answer);
      expect(names(), isEmpty, reason: answer);
    }
  });

  test('the folder could not be kept out of the backup: nothing is written', () async {
    excluded = false;
    await expectLater(store().write('app_lock.hash', 'v2:salt:hash'), throwsA(isA<FileSystemException>()));
    expect(names(), isEmpty);
    expect(calls.where((c) => c.startsWith('protect')), isEmpty);
  });

  test('no file: no secret; a part an interrupted write left is never read', () async {
    final s = store();
    expect(await s.read('app_lock.hash'), isNull);
    folder().createSync(recursive: true);
    File('${folder().path}/app_lock.hash.part').writeAsStringSync('v2:half');
    expect(await s.read('app_lock.hash'), isNull);
  });

  test("a file that is there but can't be read is unavailable, never none", () async {
    final s = store();
    await s.write('app_lock.hash', 'v2:salt:hash');
    Process.runSync('chmod', ['000', '${folder().path}/app_lock.hash']);
    await expectLater(s.read('app_lock.hash'), throwsA(isA<SecretUnavailable>()));
  });

  test('delete removes one; deleteAll removes every file, and parts left behind', () async {
    final s = store();
    await s.write('app_lock.hash', 'a');
    await s.write('app_lock.settings', 'b');
    folder().createSync(recursive: true);
    File('${folder().path}/app_lock.fails.part').writeAsStringSync('c');
    await s.delete('app_lock.hash');
    expect(names(), ['app_lock.fails.part', 'app_lock.settings']);
    expect(await s.read('app_lock.hash'), isNull);
    await s.deleteAll();
    expect(names(), isEmpty);
  });

  test('a key is a plain name: never a path, a part or a dot', () async {
    final s = store();
    for (final key in ['../journal.db', 'a/b', 'app_lock.hash.part', '.', '..', '', 'Hash']) {
      await expectLater(s.write(key, 'x'), throwsArgumentError, reason: key);
      await expectLater(s.read(key), throwsArgumentError, reason: key);
    }
    expect(names(), isEmpty);
  });
}
