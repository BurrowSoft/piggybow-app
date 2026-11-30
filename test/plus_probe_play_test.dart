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
    // A fake adb: only the phone named, only what the Play mode asks; each
    // call logged. Anything else, a cleared log included, fails loudly.
    // FAKE_PERMISSION is the app's one requested permission.
    File('${dir.path}/adb').writeAsStringSync('''#!/usr/bin/env bash
echo "\$*" >> "\$ADB_LOG"
# The exact arguments too, one call per line, each argument ended by the
# unit separator (0x1F): a filter quoted into the shell's argument runs on
# the phone; an unquoted one would be the PC's own pipe and never reach here.
for a in "\$@"; do printf '%s\\037' "\$a"; done >> "\$ADB_ARGV"; echo >> "\$ADB_ARGV"
[ "\$1" = -s ] && [ "\$2" = $serial ] || { echo "fake adb: no -s $serial: \$*" >&2; exit 2; }
shift 2
case "\$*" in
  "shell pm list packages -i $appId") echo "package:$appId  installer=\$FAKE_INSTALLER" ;;
  "shell dumpsys package $appId")
    echo "    versionCode=\$FAKE_CODE minSdk=24 targetSdk=35"
    echo "    requested permissions:"
    echo "      \$FAKE_PERMISSION"
    echo "    install permissions:" ;;
  "shell pm path $appId")
    echo "package:/data/app/x/split_config.arm64_v8a.apk"
    echo "package:/data/app/x/base.apk" ;;
  "pull /data/app/x/base.apk "*) touch "\$3" ;;
  "shell pm path com.android.vending") echo "package:/product/app/Phonesky.apk" ;;
  "shell cmd package list packages -U $appId") echo "package:$appId uid:10146" ;;
  "shell dumpsys netstats --poll") echo "Forced poll" ;;
  "shell dumpsys netstats detail") echo "UID stats:" ;;
  # adb joins its arguments with spaces and the phone's shell splits them
  # again: only a command quoted whole reaches it as meant.
  "shell date '+%m-%d %H:%M:%S.000'") echo "11-30 09:40:00.000" ;;
  "shell monkey -p $appId -c android.intent.category.LAUNCHER 1") echo "Events injected: 1" ;;
  "shell pidof $appId") echo "\$FAKE_PID" ;;
  "shell logcat -d -v threadtime -T '11-30 09:40:00.000' --pid=4242")
    echo "11-30 09:40:01.000  4242  4250 I BillingClient: Billing service connected." ;;
  "shell logcat -d -b crash -v threadtime -T '11-30 09:40:00.000' | grep "*) ;;
  "shell dumpsys jobscheduler | grep -A6 -F '$appId' || true")
    echo "  JOB #u0a146/7: 1a2b $appId/com.google.android.datatransport.runtime.scheduling.jobscheduling.JobInfoSchedulerService" ;;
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

  ({int code, String out, List<String> adb, List<List<String>> argv}) probe(Map<String, String?> env) {
    final log = File('${dir.path}/adb.log')..writeAsStringSync('');
    final argv = File('${dir.path}/adb.argv')..writeAsStringSync('');
    final base = <String, String>{
      'PATH': '${dir.path}:${Platform.environment['PATH']}',
      'ADB_LOG': log.path,
      'ADB_ARGV': argv.path,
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
      // Not the store list: unless a test says otherwise, the probe stops
      // at its own permissions check.
      'FAKE_PERMISSION': 'android.permission.NOT_THE_STORE_LIST',
      'PROBE_WAIT': '0',
      'FAKE_PID': '4242',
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
    final calls = [
      for (final l in argv.readAsLinesSync())
        if (l.isNotEmpty) (l.split('\x1f')..removeLast()),
    ];
    return (code: r.exitCode, out: '${r.stdout}${r.stderr}', adb: adb, argv: calls);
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

  test("a whole run on a real phone: its log never cleared, every log and "
      "jobs read filtered on the phone to this app, counts only printed", () {
    final r = probe({'FAKE_PERMISSION': 'android.permission.INTERNET'});
    expect(r.code, 0, reason: r.out);
    expect(r.out, contains('PROBE: the app stayed up with Play Billing started'));
    expect(r.out, contains('Play Billing lines: 1'));
    expect(r.out, contains('crashes: 0'));
    // Never the whole phone's log, never cleared.
    expect(r.adb.where((c) => RegExp(r'\blogcat\b.*(^|\s)-c(\s|$)').hasMatch(c)), isEmpty);
    final logcat = r.adb.where((c) => c.contains('logcat')).toList();
    expect(logcat, hasLength(2));
    for (final c in logcat) {
      // From the phone's own time at the launch, and filtered there: the
      // app's process, or the crash buffer's lines naming this package.
      expect(c, contains('-T '), reason: c);
      expect(c.contains('--pid=4242') || c.contains("grep -A30 -F 'Process: $appId, '"), isTrue, reason: c);
    }
    final jobs = r.adb.where((c) => c.contains('jobscheduler')).toList();
    expect(jobs, ["-s $serial shell dumpsys jobscheduler | grep -A6 -F '$appId' || true"]);
    // Each filter is part of the ONE argument the phone's shell runs: the
    // pipe never happens on the PC.
    final shellFilters = [
      for (final a in r.argv)
        if (a.length >= 4 && a[2] == 'shell' && a.skip(3).join(' ').contains('|')) a,
    ];
    expect(shellFilters, hasLength(2));
    for (final a in shellFilters) {
      expect(a, hasLength(4), reason: '$a');
      expect(a[3], contains('| grep '), reason: '$a');
    }
    expect(shellFilters.map((a) => a[3].split(' ').first), ['logcat', 'dumpsys']);
    // The phone's time and the app's log, each a whole quoted command: the
    // time's two words reach date as one argument, -T's value as one too.
    for (final first in ['date', 'logcat']) {
      final calls = [
        for (final a in r.argv)
          if (a.length >= 4 && a[2] == 'shell' && a[3].startsWith('$first ')) a,
      ];
      expect(calls, isNotEmpty, reason: first);
      for (final a in calls) {
        expect(a, hasLength(4), reason: '$a');
      }
    }
    expect(r.argv.where((a) => a.length > 2 && a[2] == 'logcat'), isEmpty, reason: 'no adb logcat, only the shell\'s');
    // The jobs' lines stay in OUT; the output has their count only.
    expect(r.out, isNot(contains('JobInfoSchedulerService')));
    expect(r.out, contains("jobs: 1 (in "));
    expect(File('${dir.path}/out/probe-jobs.txt').readAsStringSync(), contains('JobInfoSchedulerService'));
    // Nothing installed or removed, every call to the named phone.
    for (final call in r.adb) {
      expect(call, startsWith('-s $serial '));
      expect(call, isNot(matches(RegExp(r'^-s \S+ (install|uninstall)\b'))));
    }
  }, skip: !bash);

  test('the app gone by read time: "app not running" said, no --pid read, '
      'the crash lines still read, and the run fails (1)', () {
    final r = probe({'FAKE_PERMISSION': 'android.permission.INTERNET', 'FAKE_PID': ''});
    expect(r.code, 1, reason: r.out);
    expect(r.out, contains('app not running'));
    expect(r.out, contains('PROBE: the app did not stay up'));
    expect(r.adb.where((c) => c.contains('--pid')), isEmpty);
    expect(r.adb.where((c) => c.contains('-b crash')), hasLength(1));
    // The jobs' lines stay in OUT; the output has their count only.
    expect(r.out, isNot(contains('JobInfoSchedulerService')));
    expect(r.out, contains("jobs: 1 (in "));
    expect(File('${dir.path}/out/probe-jobs.txt').readAsStringSync(), contains('JobInfoSchedulerService'));
    // Nothing installed or removed, every call to the named phone.
    for (final call in r.adb) {
      expect(call, startsWith('-s $serial '));
      expect(call, isNot(matches(RegExp(r'^-s \S+ (install|uninstall)\b'))));
    }
  }, skip: !bash);
}
