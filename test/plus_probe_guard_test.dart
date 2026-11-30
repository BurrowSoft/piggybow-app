import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Plus probe's build: the one release build Plus may be in before Plus
/// ships, for its own closed-test track only. Both layers allow it only with
/// PLUS_TEST_TRACK and a build name ending in -plusprobe together, and refuse
/// every other combination: the app (AppConfig.plusProbeBuild) and the
/// Android build (build.gradle.kts). Its workflow is its own; release-aab
/// never builds it, and prod's env file never asks for it.
void main() {
  String read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');
  Map<String, dynamic> env(String name) => jsonDecode(read('env/$name.json')) as Map<String, dynamic>;

  group('the app: app_config.dart', () {
    test('a release build widens only to plusProbeBuild, from the build defines', () {
      final config = read('lib/core/app_config.dart');
      expect(config, contains("testTrack: const bool.fromEnvironment('PLUS_TEST_TRACK'),"));
      expect(config, contains("buildName: const String.fromEnvironment('FLUTTER_BUILD_NAME'),"));
      // Read once each, there and nowhere else in the app.
      for (final name in ["fromEnvironment('PLUS_TEST_TRACK')", "fromEnvironment('FLUTTER_BUILD_NAME')"]) {
        final reads = [
          for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
            if (f.path.endsWith('.dart'))
              for (final _ in name.allMatches(f.readAsStringSync())) f.path,
        ];
        expect(reads, hasLength(1), reason: name);
        expect(reads.single.replaceAll(r'\', '/'), endsWith('lib/core/app_config.dart'));
      }
    });
  });

  group('the Android build: build.gradle.kts', () {
    final gradle = read('android/app/build.gradle.kts');

    test('PLUS_TEST_TRACK and -plusprobe only ever together, in any build', () {
      expect(gradle, contains('val testTrack = dartDefines["PLUS_TEST_TRACK"] == "true"'));
      expect(gradle, contains('val probeName = android.defaultConfig.versionName.orEmpty().endsWith("-plusprobe")'));
      expect(gradle, contains('if (testTrack != probeName) {'));
    });

    test('a release with PLUS_ENABLED stops unless it is the probe build; a DSN always stops', () {
      expect(gradle, contains('val probe = testTrack && probeName'));
      expect(gradle, contains('val plus = dartDefines["PLUS_ENABLED"] == "true" && !probe'));
      expect(gradle, contains('if (release && (dsn || plus)) {'));
      // The together-check comes before the release stop, so a lone
      // PLUS_TEST_TRACK or suffix never reaches it.
      expect(gradle.indexOf('if (testTrack != probeName)'), lessThan(gradle.indexOf('if (release && (dsn || plus))')));
    });
  });

  test("CI runs the guard for real: each forbidden combination stops with its own line, "
      'the probe build and a plain release pass', () {
    final ci = read('.github/workflows/ci.yaml');
    final at = ci.indexOf('      - name: The release guard, each combination (configuration only)\n');
    expect(at, greaterThan(0));
    final next = ci.indexOf('\n      - ', at + 1);
    final step = ci.substring(at, next < 0 ? ci.length : next);
    expect(step, contains(':app:assembleStagingRelease --dry-run -Pdart-defines='));
    for (final line in [
      'case_ "no defines" 0.2.0 pass',
      'case_ "the Plus probe build" 0.2.0-plusprobe pass PLUS_ENABLED=true PLUS_TEST_TRACK=true',
      "case_ \"PLUS_ENABLED alone\" 0.2.0 'more than pig tips (PLUS_ENABLED)' PLUS_ENABLED=true",
      'case_ "PLUS_TEST_TRACK without -plusprobe" 0.2.0 "\$together" PLUS_ENABLED=true PLUS_TEST_TRACK=true',
      'case_ "-plusprobe without PLUS_TEST_TRACK" 0.2.0-plusprobe "\$together" PLUS_ENABLED=true',
      "case_ \"a DSN\" 0.2.0 'more than pig tips (SENTRY_DSN)' SENTRY_DSN=https://example.invalid/1",
      "case_ \"a DSN in the probe build\" 0.2.0-plusprobe 'more than pig tips (SENTRY_DSN)' \\",
    ]) {
      expect(step, contains(line), reason: line);
    }
    expect(step, contains('exit "\$bad"'));
    // No secret near it: the store-signing check sees a path that doesn't
    // exist (a dry run signs nothing), and the step reads no secret at all.
    expect(step, isNot(contains('secrets.')));
    expect(RegExp(r'PIGGYBOW_UPLOAD_\w+').allMatches(step).map((m) => m.group(0)).toSet(), {'PIGGYBOW_UPLOAD_KEYSTORE'});
    expect(step, contains('          PIGGYBOW_UPLOAD_KEYSTORE: /nonexistent/dry-run-only.jks\n'));
    expect(step, isNot(contains('environment:')));
    // It sits in the job that already runs Gradle, after local.properties exists.
    final trackers = ci.indexOf('  trackers:\n');
    expect(at, greaterThan(ci.indexOf('flutter build apk --config-only --flavor staging', trackers)));
  });

  group('the env files', () {
    test('only env/plusprobe.json asks for the probe build; prod, staging and dev never', () {
      for (final name in ['prod', 'staging', 'dev']) {
        expect(env(name).containsKey('PLUS_TEST_TRACK'), isFalse, reason: name);
      }
      expect(env('plusprobe')['PLUS_TEST_TRACK'], 'true');
    });

    test("env/plusprobe.json is prod's with PLUS_ENABLED and PLUS_TEST_TRACK, nothing else", () {
      final want = {...env('prod'), 'PLUS_ENABLED': 'true', 'PLUS_TEST_TRACK': 'true'};
      expect(env('plusprobe'), want);
    });
  });

  group('the workflows', () {
    test('release-aab never builds the probe', () {
      final release = read('.github/workflows/release-aab.yaml');
      expect(release, isNot(contains('PLUS_TEST_TRACK')));
      expect(release, isNot(contains('plusprobe')));
      expect(release, contains('--dart-define-from-file=env/prod.json'));
    });

    test("plusprobe-aab: manual, master only, play-upload's four secrets and no other, "
        'one define, the -plusprobe name, its own artifact, and the key removed', () {
      final w = read('.github/workflows/plusprobe-aab.yaml');
      final on = w.substring(w.indexOf('\non:\n') + 1, w.indexOf('\npermissions:'));
      expect(RegExp(r'^  (\w+):', multiLine: true).allMatches(on).map((m) => m.group(1)), ['workflow_dispatch']);
      expect(w, contains('permissions:\n  contents: read\n'));
      expect(w, contains("        if: github.ref != 'refs/heads/master'\n"));
      expect(RegExp(r'^    environment: play-upload$', multiLine: true).allMatches(w), hasLength(1));
      final jobs = w.substring(w.indexOf('\njobs:\n'));
      expect(RegExp(r'^  [\w-]+:$', multiLine: true).allMatches(jobs), hasLength(1), reason: 'one job');
      expect(RegExp(r'secrets\.(\w+)').allMatches(w).map((m) => m.group(1)).toSet(), {
        'PIGGYBOW_UPLOAD_KEYSTORE_B64',
        'PIGGYBOW_UPLOAD_STORE_PASSWORD',
        'PIGGYBOW_UPLOAD_KEY_ALIAS',
        'PIGGYBOW_UPLOAD_KEY_PASSWORD',
      });
      // Every define the build passes (the lines that start with one; the
      // check step's own text names the pattern and isn't a build line).
      expect(RegExp(r'^\s+(--dart-define\S*)', multiLine: true).allMatches(w).map((m) => m.group(1)).toList(), [
        '--dart-define-from-file=env/plusprobe.json',
      ]);
      expect(w, contains(r'[[ "$BUILD_NAME" =~ ^[0-9]+\.[0-9]+\.[0-9]+-plusprobe$ ]]'));
      expect(w, contains(r'[ "$BUILD_NAME" = "${V%%+*}-plusprobe" ]'));
      expect(w, contains(r'[ "$BUILD_NUMBER" -gt "${V##*+}" ]'));
      expect(w, contains(r'name: piggybow-plusprobe-aab-${{ inputs.build_name }}-${{ inputs.build_number }}'));
      expect(w, isNot(contains('piggybow-prod-release-aab')));
      final remove = w.indexOf('      - name: Remove the key\n        if: always()\n');
      expect(remove, greaterThan(0));
      expect(w.substring(remove), contains(r'rm -f "$RUNNER_TEMP/upload.jks"'));
      // Its permissions are the store build's, diffed as release-aab does.
      expect(w, contains('diff <(sort android/expected-permissions.txt) permissions.txt'));
    });
  });
}
