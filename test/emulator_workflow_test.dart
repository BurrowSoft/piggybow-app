import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The CI emulator job (.github/workflows/emulator.yaml and
/// tool/emulator/run.sh): manual or by label, read-only, no secrets. The APK
/// it tests is built in the same job from the commit under test, and only
/// the evidence is uploaded (decision 31). Inputs reach the shell only as
/// env, validated. Maestro is pinned by version and sha256 and sends no usage
/// data. It runs on an emulator only, and every adb call names it.
void main() {
  final wf = File('.github/workflows/emulator.yaml').readAsStringSync();
  final run = File('tool/emulator/run.sh').readAsStringSync();

  test('manual or the "emulator" label only; read-only; no secrets', () {
    expect(wf, contains('  workflow_dispatch:\n'));
    expect(
      wf,
      contains('  pull_request:\n    types: [labeled, synchronize]\n'),
    );
    expect(wf, contains("github.event.label.name == 'emulator'"));
    expect(wf, isNot(contains('push:')));
    expect(wf, isNot(contains('pull_request_target')));
    expect(wf, isNot(contains('schedule:')));
    expect(wf, contains('\npermissions:\n  contents: read\n'));
    expect(wf, isNot(contains('secrets.')));
    // Four checkouts (this workflow, the app, the commit the rows update
    // from, the flows), none keeping a token.
    expect('uses: actions/checkout@'.allMatches(wf), hasLength(4));
    expect('persist-credentials: false'.allMatches(wf), hasLength(4));
  });

  // Job-level, not workflow-level: every push to any PR starts this
  // workflow, and a run whose job is skipped must not join a group (it
  // would displace a pending dispatch).
  test('emulators side by side, never the same test twice at once; the '
      "store's build one at a time; a running one is never cancelled", () {
    expect(
      wf,
      contains(
        '\n    concurrency:\n'
        "      group: emulator-\${{ inputs.kind == 'prod-release' && 'prod-release' || "
        "format('{0}-{1}-{2}', inputs.head_sha || github.event.pull_request.head.sha, "
        "inputs.kind || 'debug', inputs.rows || inputs.tags || 'smoke') }}\n"
        '      cancel-in-progress: false\n',
      ),
    );
    expect('concurrency:'.allMatches(wf), hasLength(1));
    expect(wf, isNot(contains('\nconcurrency:')));
    // The group's parts are the inputs that make one test: the app commit,
    // the APK's kind and what runs on it; a PR's label run has none of them.
    for (final input in ['head_sha', 'kind', 'rows', 'tags']) {
      expect(wf, contains('\n      $input:\n'), reason: input);
    }
  });

  test('inputs reach the shell only as env, and are validated', () {
    final blocks = runBlocks(wf);
    expect(blocks.length, greaterThanOrEqualTo(6), reason: 'run steps found');
    for (final block in blocks) {
      expect(block, isNot(contains(r'${{')), reason: block);
    }
    for (final check in [
      r'[[ "$HEAD_SHA" =~ ^[0-9a-f]{40}$ ]]',
      r'[[ "$FLOWS_REF" =~ ^[A-Za-z0-9._/-]{1,100}$ && "$FLOWS_REF" != *..* ]]',
      r'[[ "$TAGS" =~ ^[a-z0-9_-]+(,[a-z0-9_-]+)*$ ]]',
      r'[[ "$KIND" =~ ^(debug|reminder-now|release|prod-release|plus-rows|plus-owned|plus-probe|tips-mock)$ ]]',
      r'[[ -z "$ROWS" || "$ROWS" =~ ^[a-z0-9_-]{1,40}$ ]]',
      r'[[ "$ZONE" =~ ^[A-Za-z_]+(/[A-Za-z0-9_+-]+){0,2}$ ]]',
    ]) {
      expect(wf, contains(check));
    }
    // A PR run: the PR's head, the smoke flows, the debug APK, UTC, the
    // profile's own RAM.
    expect(
      wf,
      contains(
        'HEAD_SHA=\$PR_HEAD FLOWS_REF=\$PR_HEAD TAGS=smoke KIND=debug ROWS= ZONE=UTC FAKE_NOW= RAM=\n',
      ),
    );
  });

  // Pig tips turned on (the flows tagged tips, which tap "Yes, turn on
  // tips"; rows such as group-tips and group-94l) only against this
  // runner's mock server: never a build with a real tips server in it, such
  // as the store's (prod-release). Closed by default: any row named for
  // tips is refused, and group-94l, unless it's on the list of rows that
  // never turn tips on (tips-lang, which only checks where tips are
  // offered, stays allowed on the store's build).
  test('pig tips turned on only with kind=tips-mock, refused in Inputs '
      'before anything is built; rows named for tips refused unless listed', () {
    const allow = r"tips_rows_off='^(tips-lang)$'";
    const check =
        r'[[ "$KIND" == tips-mock || ( "$TAGS" != *tips* && "$ROWS" != group-94l && ( "$ROWS" != *tips* || "$ROWS" =~ $tips_rows_off ) ) ]]';
    final inputs = wf.indexOf('\n      - name: Inputs\n');
    final at = wf.indexOf(check);
    expect(inputs, greaterThan(0));
    expect(at, greaterThan(inputs));
    expect(at, lessThan(wf.indexOf('\n      - uses: actions/checkout@')));
    expect(at, lessThan(wf.indexOf('- name: Build the APK under test')));
    // The list is set on the line right before the check, and only there.
    expect(wf, contains('          $allow\n          $check'));
    expect('tips_rows_off='.allMatches(wf), hasLength(1));
    expect(
      wf.substring(at, wf.indexOf('\n', at)),
      endsWith(
        '|| fail "pig tips turned on (tags with tips; rows named for tips but '
        'tips-lang, or group-94l): only with kind=tips-mock, its mock server"',
      ),
    );
    // The check itself, run: what it lets through and what it stops.
    if (Platform.isLinux || Platform.isMacOS) {
      bool passes(String kind, String tags, String rows) => Process.runSync(
        'bash',
        ['-c', 'KIND="\$1" TAGS="\$2" ROWS="\$3"; $allow; $check', 'bash', kind, tags, rows],
      ).exitCode == 0;
      for (final (kind, tags, rows) in [
        ('debug', 'smoke', ''), // a PR's label run
        ('tips-mock', 'tips', ''),
        ('tips-mock', 'smoke', 'group-tips'),
        ('tips-mock', 'smoke', 'group-94l'),
        ('tips-mock', 'smoke', 'tips-new'),
        // Every rows script the store's build has run, as before.
        for (final rows in [
          'tips-lang',
          'release-smoke-a',
          'release-smoke-b',
          'store-backup',
          'smoke6c',
          'group-145',
          'group-6c21',
        ])
          ('prod-release', 'smoke', rows),
        ('plus-owned', 'smoke', 'group-bk'),
      ]) {
        expect(passes(kind, tags, rows), isTrue, reason: '$kind $tags $rows');
      }
      for (final (kind, tags, rows) in [
        ('prod-release', 'tips', ''),
        ('prod-release', 'smoke,tips', ''),
        ('release', 'tips', ''),
        ('debug', 'tips', ''),
        ('prod-release', 'smoke', 'group-tips'),
        ('prod-release', 'smoke', 'group-94l'),
        ('plus-owned', 'smoke', 'group-tips'),
        // Closed by default: a new row named for tips, not on the list.
        ('prod-release', 'smoke', 'tips-new'),
        ('debug', 'smoke', 'group-tips2'),
        ('prod-release', 'smoke', 'tips-lang2'),
      ]) {
        expect(passes(kind, tags, rows), isFalse, reason: '$kind $tags $rows');
      }
    }
  });

  // The low-RAM rows: the emulator's RAM by hand, a whole number of MB from
  // 1024 to 8192; empty (the default, and every PR run) sets nothing, so the
  // device profile's own stays. Every run logs the memory it had.
  test('ram: an optional input, validated, empty sets nothing; every run logs the memory', () {
    expect(
      wf,
      contains(
        '      ram:\n'
        '        description: "The emulator\'s RAM in MB, 1024 to 8192, for the low-RAM rows (empty: the device profile\'s own)"\n'
        '        required: false\n'
        '        default: ""\n',
      ),
    );
    expect(wf, contains(r'RAM: ${{ inputs.ram }}' '\n'));
    const check =
        r'[[ -z "$RAM" || ( "$RAM" =~ ^[1-9][0-9]{3}$ && "$RAM" -ge 1024 && "$RAM" -le 8192 ) ]]';
    expect(wf, contains(check));
    expect(wf, contains(r'if [ -n "$RAM" ]; then RAM_SIZE="${RAM}M"; else RAM_SIZE=; fi'));
    expect(wf, contains(r'echo "ram_size=$RAM_SIZE"'));
    // The action writes hw.ramSize only when ram-size isn't empty.
    expect(wf, contains(r'ram-size: ${{ steps.in.outputs.ram_size }}' '\n'));
    expect('ram-size:'.allMatches(wf), hasLength(1));
    expect(wf, isNot(contains('heap-size:')));
    // The check itself, run: what it lets through and what it stops.
    if (Platform.isLinux || Platform.isMacOS) {
      bool passes(String ram) =>
          Process.runSync('bash', ['-c', 'RAM="\$1"; $check', 'bash', ram]).exitCode == 0;
      for (final ok in ['', '1024', '1536', '2048', '8192']) {
        expect(passes(ok), isTrue, reason: "'$ok'");
      }
      for (final bad in ['1023', '8193', '0999', '512', '99999', '2048M', '2 048', 'x', r'$(id)']) {
        expect(passes(bad), isFalse, reason: "'$bad'");
      }
    }
    // Every kind logs the memory, the probe too: before its branch.
    final memory = run.indexOf('echo "memory: hw.ramSize');
    expect(memory, greaterThan(run.indexOf('ro.boot.qemu')));
    expect(memory, lessThan(run.indexOf('if [ "\$KIND" = plus-probe ]; then')));
    expect(run, contains(r'"$HOME/.android/avd/test.avd/config.ini"'));
    expect(run, contains(r'dalvik.vm.heapgrowthlimit $(prop dalvik.vm.heapgrowthlimit)'));
    expect(run, contains(r'dalvik.vm.heapsize $(prop dalvik.vm.heapsize)'));
    expect(run, contains('/^MemTotal:/'));
  });

  // The rows' extra APKs: an earlier commit's, to update in place from
  // (upgrade_from), and a second kind from the head, to install over the
  // first (switch_kind: plus-rows over plus-owned ends Plus). Staging debug
  // builds only, so the runner's one debug key signs every APK and an
  // install -r is a real update; with rows only, as the rows script
  // installs them; outside the evidence, as the head's APK is.
  test('upgrade_from and switch_kind: validated, debug kinds and rows only, built outside the evidence', () {
    expect(
      wf,
      contains(
        '      upgrade_from:\n'
        '        description: "Rows only: an earlier app commit (the full sha) whose APK, in the same staging debug kind, is built too, for the rows to install first and update in place to the head\'s (UPGRADE_APK). Empty: none"\n'
        '        required: false\n'
        '        default: ""\n',
      ),
    );
    expect(wf, contains('        options: [none, debug, reminder-now, plus-rows, plus-owned, tips-mock]\n'));
    expect(wf, contains(r'UPGRADE_FROM: ${{ inputs.upgrade_from }}' '\n'));
    expect(wf, contains(r'SWITCH_KIND: ${{ inputs.switch_kind }}' '\n'));
    // A PR run builds neither.
    expect(wf, contains('            UPGRADE_FROM= SWITCH_KIND=none\n'));
    const sha = r'[[ -z "$UPGRADE_FROM" || "$UPGRADE_FROM" =~ ^[0-9a-f]{40}$ ]]';
    const kinds = r'[[ "$SWITCH_KIND" =~ ^(none|debug|reminder-now|plus-rows|plus-owned|tips-mock)$ ]]';
    for (final check in [
      sha,
      r'[[ "$UPGRADE_FROM" != "$HEAD_SHA" ]]',
      kinds,
      r'[[ "$SWITCH_KIND" != "$KIND" ]]',
      r"debug_kinds='^(debug|reminder-now|plus-rows|plus-owned|tips-mock)$'",
      r'[[ "$KIND" =~ $debug_kinds ]] || fail',
      r'[ -n "$ROWS" ] || fail',
    ]) {
      expect(wf, contains(check));
    }
    // The checkout of the earlier commit only when there's one.
    expect(
      wf,
      contains(
        "        if: \${{ steps.in.outputs.upgrade_from != '' }}\n"
        '        with:\n'
        r'          ref: ${{ steps.in.outputs.upgrade_from }}' '\n'
        '          path: app-from\n'
        '          persist-credentials: false\n',
      ),
    );
    // Built the same way as the head's staging APK, into the runner's temp
    // folder, never the evidence.
    final build = wf.substring(
      wf.indexOf('- name: Build the APK under test'),
      wf.indexOf('- name: Maestro'),
    );
    expect(build, contains(r'staging_apk . "$KIND" "$RUNNER_TEMP/under-test.apk"'));
    expect(build, contains(r'staging_apk ../app-from "$KIND" "$RUNNER_TEMP/upgrade-from.apk"'));
    expect(build, contains(r'staging_apk . "$SWITCH_KIND" "$RUNNER_TEMP/switch.apk"'));
    expect(build, isNot(contains(r'$OUT')));
    expect(
      wf,
      contains(
        r"UPGRADE_APK: ${{ steps.in.outputs.upgrade_from != '' && format('{0}/upgrade-from.apk', runner.temp) || '' }}",
      ),
    );
    expect(
      wf,
      contains(
        r"SWITCH_APK: ${{ steps.in.outputs.switch_kind != 'none' && format('{0}/switch.apk', runner.temp) || '' }}",
      ),
    );
    // run.sh hands them to the rows and never installs them itself.
    expect(run, contains('export APK HEAD_SHA FLOWS_SHA OUT SERIAL APP_ID KIND UPGRADE_APK SWITCH_APK\n'));
    expect(run, isNot(contains(r'install "$UPGRADE_APK"')));
    expect(run, isNot(contains(r'install "$SWITCH_APK"')));
    expect(run, isNot(contains(r'install -r')));
    // The checks themselves, run.
    if (Platform.isLinux || Platform.isMacOS) {
      bool passes(String check, String name, String value) =>
          Process.runSync('bash', ['-c', '$name="\$1"; $check', 'bash', value]).exitCode == 0;
      for (final ok in ['', 'a' * 40, '0123456789abcdef0123456789abcdef01234567']) {
        expect(passes(sha, 'UPGRADE_FROM', ok), isTrue, reason: "'$ok'");
      }
      for (final bad in ['a' * 39, 'A' * 40, 'master', 'a' * 41, r'$(id)']) {
        expect(passes(sha, 'UPGRADE_FROM', bad), isFalse, reason: "'$bad'");
      }
      for (final ok in ['none', 'plus-rows', 'debug']) {
        expect(passes(kinds, 'SWITCH_KIND', ok), isTrue, reason: "'$ok'");
      }
      for (final bad in ['', 'release', 'prod-release', 'plus-probe', 'plus-rows ']) {
        expect(passes(kinds, 'SWITCH_KIND', bad), isFalse, reason: "'$bad'");
      }
    }
  });

  test('the scan for expressions in run steps sees one', () {
    const sample = '''
steps:
  - name: a
    run: |
      echo "\${{ inputs.x }}"
  - run: echo ok
  - name: b
    env:
      X: \${{ inputs.x }}
''';
    expect(runBlocks(sample), hasLength(2));
    expect(runBlocks(sample).first, contains(r'${{'));
    expect(runBlocks(sample).last, 'echo ok');
  });

  test('the APK is built in this job from head_sha; only evidence leaves', () {
    final checkout = wf.indexOf(r'ref: ${{ steps.in.outputs.head }}');
    expect(checkout, greaterThan(0));
    expect(wf.indexOf('flutter build apk'), greaterThan(checkout));
    // The APK sits outside the evidence folder.
    expect(
      wf,
      contains(
        r'cp "build/app/outputs/flutter-apk/$built" "$RUNNER_TEMP/under-test.apk"',
      ),
    );
    expect(wf, contains(r'OUT: ${{ runner.temp }}/evidence'));
    // The guard, then the only upload: the evidence, 3 days.
    final guard = wf.indexOf('- name: No installable file in the evidence');
    final upload = wf.indexOf('uses: actions/upload-artifact@');
    expect(guard, greaterThan(0));
    expect(upload, greaterThan(guard));
    expect('actions/upload-artifact'.allMatches(wf), hasLength(1));
    for (final ext in [
      'apk',
      'aab',
      'apks',
      'ipa',
      'dex',
      'jar',
      'so',
      'zip',
      'jks',
      'p12',
      'keystore',
    ]) {
      expect(
        wf.substring(guard, upload),
        contains("-iname '*.$ext'"),
        reason: ext,
      );
    }
    final step = wf.substring(upload);
    // Even after a cancel or the job's time limit, the evidence so far is
    // guarded, then kept.
    expect(
      wf.substring(guard, upload),
      contains(r'        if: ${{ always() }}' '\n'),
    );
    expect(
      step,
      contains(
        r"        if: ${{ always() && steps.guard.outcome == 'success' }}"
        '\n',
      ),
    );
    expect(
      step,
      contains(
        r'path: ${{ runner.temp }}/evidence'
        '\n',
      ),
    );
    expect(step, contains('retention-days: 3\n'));
  });

  // The store's build on the emulator (decision 64): the prod flavour in
  // release with R8 and env/prod.json, signed with a key made in the job and
  // deleted after the build, never the upload key; the flows drive the
  // store's package; no fixed clock.
  test('prod-release: the store build, with a throwaway key', () {
    expect(
      wf,
      contains(
        'options: [debug, reminder-now, release, prod-release, plus-rows, plus-owned, plus-probe, tips-mock]',
      ),
    );
    expect(wf, contains(r'[[ "$KIND" != prod-release || -z "$FAKE_NOW" ]]'));
    expect(
      wf,
      contains(
        'if [ "\$KIND" = prod-release ]; then APP_ID=com.burrowsoft.piggybow; '
        'else APP_ID=com.burrowsoft.piggybow.staging; fi',
      ),
    );
    expect(wf, contains(r'APP_ID: ${{ steps.in.outputs.app_id }}'));
    final build = wf.substring(
      wf.indexOf('- name: Build the APK under test'),
      wf.indexOf('- name: Maestro'),
    );
    final trap = build.indexOf(
      r'''trap 'rm -f "$RUNNER_TEMP/throwaway.jks"' EXIT''',
    );
    final keytool = build.indexOf('keytool -genkeypair');
    expect(trap, greaterThan(0));
    expect(keytool, greaterThan(trap));
    expect(build, contains(r'pass=$(openssl rand -hex 16)'));
    // The throwaway password is masked before anything could print it.
    final mask = build.indexOf(r'echo "::add-mask::$pass"');
    expect(mask, greaterThan(build.indexOf(r'pass=$(openssl rand -hex 16)')));
    expect(keytool, greaterThan(mask));
    expect(build, contains('-dname "CN=Piggybow CI throwaway"'));
    expect(wf, isNot(contains('Piggybow Upload')));
    expect(build, contains(r'cp env/prod.json "$RUNNER_TEMP/defines.json"'));
    final prodBuild = build.indexOf(
      r'flutter build apk --release --flavor prod --dart-define-from-file="$RUNNER_TEMP/defines.json"',
    );
    expect(prodBuild, greaterThan(keytool));
    expect(
      build.indexOf(r'rm -f "$RUNNER_TEMP/throwaway.jks"', prodBuild),
      greaterThan(prodBuild),
    );
    expect(build, contains('built=app-prod-release.apk'));
    // The installed app's permissions go into the evidence, for the rows.
    final installed = run.indexOf(r'echo "installed = built ($installed)"');
    final perms = run.indexOf(
      r'grep -A30 "requested permissions" <<< "$pkg" > "$OUT/permissions.txt"',
    );
    expect(perms, greaterThan(installed));
    expect(run.indexOf('maestro --device'), greaterThan(perms));
  });

  // Pig tips from the tester's mock tips server (started by the rows script
  // on the runner): only in tips-mock, a staging debug build, the one kind
  // of build the app reads TIPS_TEST_URL in. Never the store's build.
  test('tips-mock: the mock tips server only in its staging debug build', () {
    final build = wf.substring(
      wf.indexOf('- name: Build the APK under test'),
      wf.indexOf('- name: Maestro'),
    );
    final prod = build.substring(
      build.indexOf('if [ "\$KIND" = prod-release ]; then'),
      build.indexOf('          else\n'),
    );
    expect(prod, isNot(contains('TIPS_TEST_URL')));
    expect(prod, isNot(contains('AI_TIPS_ENABLED')));
    // Each define on exactly two lines, matched literally: tips-mock's words
    // in the kinds' description, and its one jq line. TIPS_TEST_URL's is the
    // jq program's last line: its closing quote and the shell's line
    // continuation.
    for (final (define, line) in [
      ('AI_TIPS_ENABLED', r'| if $kind == "tips-mock" then .AI_TIPS_ENABLED = "true" else . end'),
      (
        'TIPS_TEST_URL',
        r'| if $kind == "tips-mock" then .TIPS_TEST_URL = "http://10.0.2.2:8787" else . end' "' \\",
      ),
    ]) {
      final lines = [
        for (final l in wf.split('\n'))
          if (l.contains(define)) l.trim(),
      ];
      expect(lines, hasLength(2), reason: "$define: the kinds' description and its one jq line");
      expect(lines.first, startsWith('description: "The APK:'), reason: define);
      expect(
        lines.first,
        contains('tips-mock (staging debug + AI_TIPS_ENABLED + TIPS_TEST_URL=http://10.0.2.2:8787:'),
        reason: define,
      );
      expect(lines.last, line, reason: define);
    }
    expect('AI_TIPS_ENABLED = '.allMatches(wf), hasLength(1));
    expect('TIPS_TEST_URL = '.allMatches(wf), hasLength(1));
    // No build case of its own: a staging debug build.
    expect(build, isNot(contains('tips-mock)')));
    expect(build, contains('*) mode=--debug; built=app-staging-debug.apk ;;'));
  });

  // Decision 79: Plus on the emulator, in its three staging kinds only. The
  // tester's rows get the rows' fake store (debug builds), owning Plus in
  // plus-owned; the probe gets
  // the real Play Billing layer in a profile build without the network-state
  // permission, as the store build will be, on a Play Store image.
  test('plus-rows, plus-owned and plus-probe: Plus only in their staging builds; the '
      "probe's manifest change in the runner only", () {
    final build = wf.substring(
      wf.indexOf('- name: Build the APK under test'),
      wf.indexOf('- name: Maestro'),
    );
    final prod = build.substring(
      build.indexOf('if [ "\$KIND" = prod-release ]; then'),
      build.indexOf('          else\n'),
    );
    expect(prod, isNot(contains('PLUS')), reason: "the store's build never has Plus");
    expect(
      build,
      contains(
        r'| if $kind == "plus-rows" or $kind == "plus-owned" or $kind == "plus-probe" then .PLUS_ENABLED = "true" else . end',
      ),
    );
    expect(
      build,
      contains(
        r'| if $kind == "plus-rows" or $kind == "plus-owned" then .PLUS_FAKE_STORE = "true" else . end',
      ),
    );
    expect(
      build,
      contains(r'| if $kind == "plus-owned" then .PLUS_ROWS_OWNED = "true" else . end'),
    );
    expect('PLUS_ENABLED = '.allMatches(wf), hasLength(1));
    expect('PLUS_FAKE_STORE = '.allMatches(wf), hasLength(1));
    expect('PLUS_ROWS_OWNED = '.allMatches(wf), hasLength(1));
    // plus-owned is only ever picked by hand: it isn't the input's default,
    // and a pull request's run is always debug (above). It has no build case
    // of its own, so it stays a staging debug build.
    expect(
      wf,
      contains(
        '        options: [debug, reminder-now, release, prod-release, plus-rows, plus-owned, plus-probe, tips-mock]\n'
        '        default: debug\n',
      ),
    );
    expect(build, isNot(contains('plus-owned)')));
    // plus-rows and plus-owned are debug builds (the fake store also needs
    // kDebugMode).
    expect(build, contains('*) mode=--debug; built=app-staging-debug.apk ;;'));
    // The store build's permissions: the release overlay becomes this
    // runner's profile overlay, checked byte for byte.
    final probe = build.substring(build.indexOf('plus-probe)\n'));
    expect(
      probe,
      contains(
        'cp android/app/src/release/AndroidManifest.xml android/app/src/profile/AndroidManifest.xml\n'
        '                cmp -s android/app/src/release/AndroidManifest.xml android/app/src/profile/AndroidManifest.xml\n'
        '                mode=--profile; built=app-staging-profile.apk ;;',
      ),
    );
    // Never committed: the repo's profile overlay keeps INTERNET for the
    // Flutter tool, and removes nothing.
    final profile = File('android/app/src/profile/AndroidManifest.xml').readAsStringSync();
    expect(profile, contains('android.permission.INTERNET'));
    expect(profile, isNot(contains('tools:node="remove"')));
    // The probe reads the app's own expected permissions.
    expect(wf, contains(r'APP_DIR: ${{ github.workspace }}/app' '\n'));
    // The probe runs before run.sh's device set-up (adb root, which a Play
    // Store image lacks), after the emulator check.
    final branch = run.indexOf('if [ "\$KIND" = plus-probe ]; then');
    expect(branch, greaterThan(run.indexOf('ro.boot.qemu')));
    expect(branch, lessThan(run.indexOf('setprop persist.sys.timezone')));
    expect(run, contains(r'bash "$(dirname "$0")/plus_probe.sh"'));
  });

  // The app's own network use, for the evidence: the store build sends
  // nothing with pig tips off, and the Plus probe records what Play Billing
  // sends. One uid's bytes, through the named emulator only.
  test("net_bytes.sh: one uid's bytes from netstats, and the probe reads it around the wait", () {
    final net = File('tool/emulator/net_bytes.sh').readAsStringSync();
    expect(net, contains('set -Eeuo pipefail\n'));
    final code = net
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('#'))
        .toList();
    final adb = [
      for (final l in code)
        if (RegExp(r'(^|[^\w-])adb(\s|$)').hasMatch(l)) l.trim(),
    ];
    expect(adb, [r'A() { adb -s "$SERIAL" "$@"; }']);
    expect(net, contains(r'A shell cmd package list packages -U "$APP_ID"'));
    expect(net, contains('A shell dumpsys netstats --poll'));
    expect(net, contains('A shell dumpsys netstats detail'));
    // The app's own uid and its totals (tag 0x0) only: never another app's.
    expect(net, contains(r'index($0, " uid=" uid " ") > 0 && index($0, " tag=0x0") > 0'));
    final probe = File('tool/emulator/plus_probe.sh').readAsStringSync();
    expect(probe, contains(r'NET="$(dirname "$0")/net_bytes.sh"'));
    final before = probe.indexOf(r'net_before=$(bash "$NET"');
    final after = probe.indexOf(r'net_after=$(bash "$NET"');
    expect(before, greaterThan(0));
    expect(before, lessThan(probe.indexOf('A shell monkey')));
    expect(after, greaterThan(probe.indexOf(r'sleep "$WAIT"')));
  });

  test("plus_probe.sh: every adb call names the emulator; the app checked, "
      'and only the lines that matter kept', () {
    final probe = File('tool/emulator/plus_probe.sh').readAsStringSync();
    expect(probe, contains('set -Eeuo pipefail\n'));
    // A failed command never reads as "the app died": 8 while setting up,
    // 9 while reading the result.
    final setup = probe.indexOf(
      '''trap 'echo "STOP: a set-up step failed (line \$LINENO)"; exit 8' ERR''',
    );
    final install = probe.indexOf(r'A install "$APK"');
    final launch = probe.indexOf('A shell monkey');
    final reading = probe.indexOf(
      '''trap 'echo "STOP: reading the result failed (line \$LINENO)"; exit 9' ERR''',
    );
    expect(setup, greaterThan(0));
    expect(install, greaterThan(setup));
    expect(launch, greaterThan(install));
    expect(reading, greaterThan(launch));
    expect(probe.indexOf('A logcat -d'), greaterThan(reading));
    // Exactly the store build's permissions, or no probe.
    expect(probe, contains(r'"$APP_DIR/android/expected-permissions.txt"'));
    expect(probe, contains(r'if ! diff -u "$RUNNER_TEMP/expected.txt" "$OUT/permissions.txt"; then'));
    expect(probe, contains("STOP: the permissions aren't the store build's\"; exit 7"));
    final code = probe
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('#'))
        .toList();
    final adb = [
      for (final l in code)
        if (RegExp(r'(^|[^\w-])adb(\s|$)').hasMatch(l)) l.trim(),
    ];
    expect(adb, [r'A() { adb -s "$SERIAL" "$@"; }']);
    expect(probe, contains(r'[ "$installed" != "$built" ]'));
    expect(probe, contains('STOP: no Play Store app on this image'));
    // The whole log stays on the runner; the evidence is its filtered lines.
    expect(probe, contains(r'rm -f "$RUNNER_TEMP/logcat.txt"'));
    expect(probe, contains(r'> "$OUT/probe-logcat.txt"'));
    expect(probe, isNot(contains(r'> "$OUT/logcat')));
    expect(probe, contains('PROBE: the app did not stay up"; exit 1'));
  });

  test('no env value is printed', () {
    expect(wf, contains(r'rm -f "$RUNNER_TEMP/defines.json"'));
    expect(wf, isNot(contains('cat "\$RUNNER_TEMP/defines.json"')));
    expect(wf, isNot(contains('cat env/')));
  });

  test('Maestro pinned by version and sha256, sending no usage data', () {
    expect(wf, contains('  MAESTRO_VERSION: 2.12.1\n'));
    expect(wf, contains(RegExp(r'  MAESTRO_SHA256: [0-9a-f]{64}\n')));
    expect(wf, contains(r'sha256sum -c -'));
    expect(wf, contains('  MAESTRO_CLI_NO_ANALYTICS: 1\n'));
  });

  test('Android 14 (API 34), the emulator action pinned by sha', () {
    expect(wf, contains('api-level: 34\n'));
    // The image: google_apis, or the Play Store image for the Plus probe
    // only, from the validated kind.
    expect(wf, contains(r'target: ${{ steps.in.outputs.target }}' '\n'));
    expect(
      wf,
      contains(
        'if [ "\$KIND" = plus-probe ]; then TARGET=google_apis_playstore; '
        'else TARGET=google_apis; fi',
      ),
    );
    expect('google_apis_playstore'.allMatches(wf), hasLength(1));
    expect(
      wf,
      contains(
        RegExp(
          r'uses: reactivecircus/android-emulator-runner@[0-9a-f]{40} # v\d',
        ),
      ),
    );
    expect(
      wf,
      contains(
        r'          script: bash "$GITHUB_WORKSPACE/ci/tool/emulator/run.sh"; s=$?; '
        r'bash "$GITHUB_WORKSPACE/ci/tool/emulator/stop.sh"; exit $s'
        '\n',
      ),
    );
    expect('script:'.allMatches(wf), hasLength(1));
  });

  // The first label run died at boot: "Not enough space to create userdata
  // partition" (3.5 GB left on /, 7.4 GB needed).
  test('room for the emulator: a 4 GB data partition, on the larger disk', () {
    expect(wf, contains('disk-size: 4096M\n'));
    expect(wf, contains(r'ln -sfn /mnt/avd "$HOME/.android/avd"'));
    final copy = wf.indexOf(r'cp "build/app/outputs/flutter-apk/$built"');
    expect(wf.indexOf('rm -rf build\n'), greaterThan(copy));
    expect(
      wf.indexOf('rm -rf build\n'),
      lessThan(wf.indexOf('android-emulator-runner@')),
    );
  });

  test('a failed step still leaves a reason in the evidence', () {
    final step = wf.indexOf(
      "- name: If a step failed, the disk and the emulator's setup",
    );
    expect(step, greaterThan(wf.indexOf('android-emulator-runner@')));
    expect(
      step,
      lessThan(wf.indexOf('- name: No installable file in the evidence')),
    );
    final body = wf.substring(
      step,
      wf.indexOf('- name: No installable file in the evidence'),
    );
    expect(body, contains(r'if: ${{ failure() }}'));
    expect(body, contains(r'> "$OUT/boot.txt"'));
  });

  // The first journal run's upload failed: a flow name with quotes became a
  // Maestro folder name, and artifact paths can't hold " : < > | * ?.
  test('evidence names are made safe for the upload, before the guard', () {
    final guard = wf.indexOf('- name: No installable file in the evidence');
    final upload = wf.indexOf('uses: actions/upload-artifact@');
    final step = wf.substring(guard, upload);
    final rename = step.indexOf(
      "find \"\$OUT\" -depth -name '*[\":<>|*?]*' -print0",
    );
    expect(rename, greaterThan(0));
    expect(step, contains("tr '\":<>|*?' '_______'"));
    // A clash fails the step; nothing is overwritten.
    expect(step, contains(r'if [ -e "$to" ]; then echo'));
    expect(step, contains(r'mv -n -- "$p" "$to"'));
    expect(rename, lessThan(step.indexOf("-iname '*.apk'")));
  });

  test('run.sh: an emulator only, and every adb call names it', () {
    expect(run, contains('emulator-*) ;;'));
    expect(run, contains('ro.kernel.qemu'));
    expect(run, contains('ro.boot.qemu'));
    final code = run
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('#'))
        .toList();
    final adb = [
      for (final l in code)
        if (RegExp(r'(^|[^\w-])adb(\s|$)').hasMatch(l)) l.trim(),
    ];
    expect(adb, [r'A() { adb -s "$SERIAL" "$@"; }']);
  });

  test('run.sh: the zone, gesture navigation and en-US are checked', () {
    expect(run, contains('setprop persist.sys.timezone "\$ZONE"'));
    // adbd can drop the first connection while it restarts as root: one
    // more try once the device is back, and a second failure still stops.
    expect(
      run,
      contains(
        '  A root >/dev/null || { sleep 3; A wait-for-device; A root >/dev/null; }\n'
        '  A wait-for-device\n',
      ),
    );
    expect(run, contains('STOP: the zone is'));
    expect(run, contains('navbar.gestural'));
    expect(run, contains('STOP: the locale is'));
  });

  test(
    'run.sh: the installed APK is the one built; rows get APK + HEAD_SHA',
    () {
      expect(run, contains(r'A pull "$path" "$RUNNER_TEMP/installed.apk"'));
      expect(run, contains(r'[ "$installed" != "$built" ]'));
      expect(
        run,
        contains('export APK HEAD_SHA FLOWS_SHA OUT SERIAL APP_ID KIND UPGRADE_APK SWITCH_APK\n'),
      );
      expect(run, contains(r'rows="$FLOWS_DIR/tool/device-rows/$ROWS.sh"'));
      expect(run, contains('--test-output-dir "\$OUT/maestro"'));
      // Relative outputs (takeScreenshot files) land in the evidence: the
      // script works from it before the rows or Maestro run.
      final cd = run.indexOf('\ncd "\$OUT"\n');
      expect(cd, greaterThan(0));
      expect(run.indexOf('bash "\$rows"'), greaterThan(cd));
      expect(run.indexOf('maestro --device'), greaterThan(cd));
    },
  );

  // Decision 45: the logcat is evidence only when a flow fails.
  test('run.sh: Maestro\'s logs are dropped only after every flow passed', () {
    expect(run, contains('set -euo pipefail\n'));
    final logs = run.indexOf(
      'find "\$OUT/maestro" -type d -name logs -prune -exec rm -rf {} +',
    );
    expect(logs, greaterThan(run.indexOf('maestro --device')));
    expect(run.substring(logs), isNot(contains('maestro --device')));
  });

  test('both commits are logged: the app built and the flows run', () {
    expect(wf, contains(r'FLOWS_REF: ${{ steps.in.outputs.flows }}'));
    expect(run, contains(r'FLOWS_SHA=$(git -C "$FLOWS_DIR" rev-parse HEAD)'));
    expect(run, contains(r'flows $FLOWS_REF = $FLOWS_SHA'));
  });

  test("the tester's smoke files are carried as they are", () {
    for (final f in [
      '.maestro/config.yaml',
      '.maestro/subflows/fresh_launch.yaml',
      '.maestro/flows/pb1/00_smoke_launch.yaml',
    ]) {
      expect(File(f).readAsStringSync(), isNot(contains('\r')), reason: f);
    }
    expect(
      File('.maestro/flows/pb1/00_smoke_launch.yaml').readAsStringSync(),
      contains('tags: [pb1, smoke]'),
    );
  });

  // Once the emulator action's own shutdown ("emu kill", then an unbounded
  // wait) ran into the job's time limit: qemu never exited, and a run whose
  // rows had passed came out cancelled with no evidence.
  final stop = File('tool/emulator/stop.sh').readAsStringSync();

  test('stop.sh: an emulator only, every adb call names it, and it never '
      'fails the step', () {
    expect(stop, contains('emulator-*) ;;'));
    final code = stop
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('#'))
        .toList();
    final adb = [
      for (final l in code)
        if (RegExp(r'(^|[^\w-$])adb(\s|$)').hasMatch(l)) l.trim(),
    ];
    expect(adb, [r'adb -s "$SERIAL" emu kill 2>&1 || true']);
    // Only the emulator's own processes, by their program file, by PID.
    expect(stop, contains(r'exe=$(readlink "$p/exe" 2>/dev/null) || continue'));
    expect(stop, contains(r'case "$exe" in "$root"/*) echo "${p#/proc/}" ;; esac'));
    expect(stop, contains(r'kill -9 $left'));
    expect(stop, isNot(contains('pkill')));
    expect(stop, isNot(contains('killall')));
    for (final l in code.where((l) => RegExp(r'\bexit\b').hasMatch(l))) {
      expect(l, contains('exit 0'), reason: l);
    }
  });

  group('stop.sh, run', () {
    final canRun = Platform.isLinux;
    late Directory tmp;
    late String fakeEmulator;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('emu-stop');
      // A stand-in emulator: a copy of bash under the SDK's emulator/, which
      // waits in a builtin (no child process). Not a copy of sleep: a
      // multi-call coreutils binary picks its tool by its name.
      Directory('${tmp.path}/sdk/emulator/qemu').createSync(recursive: true);
      fakeEmulator = '${tmp.path}/sdk/emulator/qemu/qemu-system-x86_64-headless';
      final bash = (Process.runSync('bash', ['-c', 'command -v bash']).stdout as String).trim();
      File(File(bash).resolveSymbolicLinksSync()).copySync(fakeEmulator);
      Process.runSync('chmod', ['+x', fakeEmulator]);
      Directory('${tmp.path}/bin').createSync();
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    /// stop.sh with a fake adb whose `emu kill` runs [onKill].
    Future<(ProcessResult, int?)> stopWith(String onKill) async {
      final emu = await Process.start(fakeEmulator, ['-c', 'read -r -t 300 _; :']);
      File('${tmp.path}/bin/adb').writeAsStringSync(
        '#!/bin/sh\n'
        'echo "adb \$*" >> "${tmp.path}/adb.log"\n'
        '$onKill\n',
      );
      Process.runSync('chmod', ['+x', '${tmp.path}/bin/adb']);
      final r = Process.runSync('bash', ['tool/emulator/stop.sh'], environment: {
        'PATH': '${tmp.path}/bin:${Platform.environment['PATH']}',
        'ANDROID_HOME': '${tmp.path}/sdk',
        'STOP_WAIT': '2',
        'EMU_PID': '${emu.pid}',
      });
      final code = await emu.exitCode.timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          emu.kill(ProcessSignal.sigkill);
          return 999;
        },
      );
      return (r, code);
    }

    test('an emulator that exits on emu kill: stopped, nothing killed', () async {
      final (r, code) = await stopWith(r'kill "$EMU_PID"');
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect(File('${tmp.path}/adb.log').readAsStringSync(),
          'adb -s emulator-5554 emu kill\n');
      expect(r.stdout, contains('emulator stopped\n'));
      expect(r.stdout, isNot(contains('SIGKILL')));
      expect(code, -15);
    }, skip: canRun ? false : 'needs Linux /proc');

    test('an emulator that stays up: SIGKILL after the wait, by PID', () async {
      final (r, code) = await stopWith('true');
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect(r.stdout, contains('emulator still up after 2s: SIGKILL to 1 process(es)\n'));
      expect(r.stdout, contains('emulator stopped (killed)\n'));
      expect(code, -9);
    }, skip: canRun ? false : 'needs Linux /proc');

    test('the step: stop.sh runs whatever run.sh returned, and the result '
        "stays run.sh's", () {
      final line = RegExp(r'          script: (.*)\n').firstMatch(wf)![1]!;
      final ws = '${tmp.path}/ws';
      Directory('$ws/ci/tool/emulator').createSync(recursive: true);
      for (final rc in [0, 3]) {
        File('$ws/ci/tool/emulator/run.sh').writeAsStringSync('echo run; exit $rc\n');
        File('$ws/ci/tool/emulator/stop.sh').writeAsStringSync('echo stop; exit 0\n');
        final r = Process.runSync('sh', ['-c', line],
            environment: {'GITHUB_WORKSPACE': ws});
        expect(r.exitCode, rc);
        expect(r.stdout, 'run\nstop\n');
      }
    }, skip: canRun ? false : 'needs sh');
  });
}

/// The bodies of a workflow's `run:` steps, block or one-line.
List<String> runBlocks(String yaml) {
  final lines = yaml.split('\n');
  final blocks = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final m = RegExp(r'^(\s*)(- )?run: ?(.*)$').firstMatch(lines[i]);
    if (m == null) continue;
    final indent = m.group(1)!.length + (m.group(2)?.length ?? 0);
    final rest = m.group(3)!;
    if (rest.isNotEmpty && rest != '|' && rest != '>') {
      blocks.add(rest);
      continue;
    }
    final body = <String>[];
    for (var j = i + 1; j < lines.length; j++) {
      final l = lines[j];
      if (l.trim().isNotEmpty && l.length - l.trimLeft().length <= indent) {
        break;
      }
      body.add(l);
    }
    blocks.add(body.join('\n'));
  }
  return blocks;
}
