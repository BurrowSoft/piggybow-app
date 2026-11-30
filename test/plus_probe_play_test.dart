import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// tool/emulator/plus_probe.sh with INSTALLED_FROM_PLAY=1, run against a fake
/// adb and a fake apksigner: every missing or malformed argument stops before
/// adb is called at all; an app Play didn't install, another versionCode or
/// another signing certificate stops (7) before the probe; and nothing is
/// ever installed or removed. Every adb call names the phone.
void main() {
  final bash = Platform.isLinux || Platform.isMacOS;
  const serial = 'phone-under-test';
  const appId = 'com.burrowsoft.piggybow';
  const cert = 'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90';
  // The same digest as Play Console shows it: upper case, with colons.
  final certAsShown = [
    for (var i = 0; i < cert.length; i += 2) cert.substring(i, i + 2).toUpperCase(),
  ].join(':');
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('probe-play');
    // A fake adb: only the phone named, only what the Play mode asks before
    // the probe; each call logged. Anything else fails loudly.
    File('${dir.path}/adb').writeAsStringSync('''#!/usr/bin/env bash
echo "\$*" >> "\$ADB_LOG"
[ "\$1" = -s ] && [ "\$2" = $serial ] || { echo "fake adb: no -s $serial: \$*" >&2; exit 2; }
shift 2
case "\$*" in
  "shell pm list packages -i $appId") echo "package:$appId  installer=\$FAKE_INSTALLER" ;;
  "shell dumpsys package $appId")
    echo "    versionCode=\$FAKE_CODE minSdk=24 targetSdk=35"
    echo "    requested permissions:"
    echo "      android.permission.NOT_THE_STORE_LIST"
    echo "    install permissions:" ;;
  "shell pm path $appId")
    echo "package:/data/app/x/split_config.arm64_v8a.apk"
    echo "package:/data/app/x/base.apk" ;;
  "pull /data/app/x/base.apk "*) touch "\$3" ;;
  *) echo "fake adb: unexpected \$*" >&2; exit 2 ;;
esac
''');
    File('${dir.path}/apksigner').writeAsStringSync('''#!/usr/bin/env bash
[ "\$1 \$2" = "verify --print-certs" ] && [ -f "\$3" ] || exit 2
echo "Signer #1 certificate DN: CN=Android"
echo "Signer #1 certificate SHA-256 digest: \$FAKE_CERT"
''');
    Directory('${dir.path}/app/android').createSync(recursive: true);
    File('${dir.path}/app/android/expected-permissions.txt').writeAsStringSync('android.permission.INTERNET\n');
    Directory('${dir.path}/out').createSync();
    if (bash) {
      Process.runSync('chmod', ['+x', '${dir.path}/adb', '${dir.path}/apksigner']);
    }
  });
  tearDown(() => dir.deleteSync(recursive: true));

  ({int code, String out, List<String> adb}) probe(Map<String, String?> env) {
    final log = File('${dir.path}/adb.log')..writeAsStringSync('');
    final base = <String, String>{
      'PATH': '${dir.path}:${Platform.environment['PATH']}',
      'ADB_LOG': log.path,
      'RUNNER_TEMP': dir.path,
      'INSTALLED_FROM_PLAY': '1',
      'APP_DIR': '${dir.path}/app',
      'OUT': '${dir.path}/out',
      'SERIAL': serial,
      'APP_ID': appId,
      'EXPECT_VERSION_CODE': '2',
      'EXPECT_CERT_SHA256': certAsShown,
      'APKSIGNER': '${dir.path}/apksigner',
      'FAKE_INSTALLER': 'com.android.vending',
      'FAKE_CODE': '2',
      'FAKE_CERT': certAsShown,
    };
    // Unset is empty: the script treats both alike.
    for (final e in env.entries) {
      base[e.key] = e.value ?? '';
    }
    final r = Process.runSync(
      'bash',
      ['tool/emulator/plus_probe.sh'],
      environment: base,
    );
    final adb = log.readAsLinesSync().where((l) => l.isNotEmpty).toList();
    return (code: r.exitCode, out: '${r.stdout}${r.stderr}', adb: adb);
  }

  test('a bad or missing argument stops (8) before adb is called', () {
    for (final (name, env, says) in <(String, Map<String, String?>, String)>[
      ('INSTALLED_FROM_PLAY not 1', {'INSTALLED_FROM_PLAY': 'yes'}, 'STOP: INSTALLED_FROM_PLAY is 1 or unset'),
      ('no EXPECT_VERSION_CODE', {'EXPECT_VERSION_CODE': null}, 'STOP: EXPECT_VERSION_CODE is not set'),
      ('no EXPECT_CERT_SHA256', {'EXPECT_CERT_SHA256': null}, 'STOP: EXPECT_CERT_SHA256 is not set'),
      ('no APKSIGNER', {'APKSIGNER': null}, 'STOP: APKSIGNER is not set'),
      ('no SERIAL', {'SERIAL': null}, 'STOP: SERIAL is not set'),
      ('a versionCode that is not a number', {'EXPECT_VERSION_CODE': '2a'}, "STOP: EXPECT_VERSION_CODE isn't a number"),
      ('a digest that is not SHA-256', {'EXPECT_CERT_SHA256': 'AB:CD'}, "STOP: EXPECT_CERT_SHA256 isn't a SHA-256 digest"),
      ('an apksigner that is not there', {'APKSIGNER': '${dir.path}/nothing'}, "STOP: APKSIGNER isn't a file"),
    ]) {
      final r = probe(env);
      expect(r.code, 8, reason: '$name: ${r.out}');
      // Its own stop, never another one (such as an APK the Play mode
      // doesn't need).
      expect(r.out, contains(says), reason: name);
      expect(r.adb, isEmpty, reason: name);
    }
  }, skip: !bash);

  test("Play mode needs no APK: it's never built or installed here", () {
    final r = probe({'APK': null});
    expect(r.out, isNot(contains('APK is not set')));
    expect(r.out, contains('installed from Play: versionCode 2'));
  }, skip: !bash);

  test("not Play's install, another versionCode, another certificate: 7, before the probe", () {
    for (final (name, env, says) in <(String, Map<String, String?>, String)>[
      ('installed by hand', {'FAKE_INSTALLER': 'com.google.android.packageinstaller'}, "wasn't installed by Play"),
      ('another versionCode', {'FAKE_CODE': '3'}, 'versionCode 3, not 2'),
      ('another certificate', {'FAKE_CERT': '00:${certAsShown.substring(3)}'}, "not signed with Play's app-signing certificate"),
    ]) {
      final r = probe(env);
      expect(r.code, 7, reason: '$name: ${r.out}');
      expect(r.out, contains(says), reason: name);
      expect(r.out, isNot(contains('installed from Play:')), reason: name);
    }
  }, skip: !bash);

  test('all three hold: on to the probe, which then checks the permissions; '
      'nothing installed or removed, every call to the named phone', () {
    final r = probe({});
    expect(r.out, contains("installed from Play: versionCode 2, Play's app-signing certificate"));
    // The fake's permissions aren't the store list: the probe's own stop.
    expect(r.code, 7, reason: r.out);
    expect(r.out, contains("STOP: the permissions aren't the store build's"));
    expect(r.adb, isNotEmpty);
    for (final call in r.adb) {
      expect(call, startsWith('-s $serial '));
      expect(call, isNot(matches(RegExp(r'^-s \S+ (install|uninstall)\b'))));
    }
    // The pulled APK doesn't stay behind.
    expect(File('${dir.path}/installed.apk').existsSync(), isFalse);
  }, skip: !bash);
}
