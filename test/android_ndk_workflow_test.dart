import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The NDK the Android build uses is in place before Gradle runs: Gradle's
/// own install tries once, and a corrupt download failed whole jobs. A
/// composite action installs it with three checked tries, from a cache
/// keyed on its version: ci.yaml saves it, and the workflows that build a
/// pull request's code only restore it. Their downloads retry too.
///
/// The workflows a pull request can't run for real yet (the signed builds,
/// and the ones that deploy or call the server) get the same in a follow-up
/// that waits for their first real run; they're [held] here, by name.
void main() {
  String read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');
  const action = '.github/actions/android-ndk/action.yml';
  const held = {
    'release-aab.yaml',
    'plusprobe-aab.yaml',
    'supabase-prod.yaml',
    'supabase-staging.yaml',
    'pig-tips-run.yaml',
  };

  /// The Flutter SDK the tests run on.
  Directory flutterRoot() {
    final env = Platform.environment['FLUTTER_ROOT'];
    if (env != null && env.isNotEmpty) return Directory(env);
    var dir = File(Platform.resolvedExecutable).parent;
    while (dir.path != dir.parent.path) {
      if (Directory('${dir.path}/packages/flutter_tools').existsSync()) return dir;
      dir = dir.parent;
    }
    throw StateError('no Flutter SDK above ${Platform.resolvedExecutable}');
  }

  /// Each job under `jobs:` in [yaml]: its id and its text.
  List<(String, String)> jobs(String yaml) {
    final lines = yaml.split('\n');
    final found = <(String, String)>[];
    String? id;
    final body = StringBuffer();
    for (final line in lines.skip(lines.indexOf('jobs:') + 1)) {
      final job = RegExp(r'^  ([A-Za-z0-9_-]+):\s*$').firstMatch(line);
      if (job != null) {
        if (id != null) found.add((id, '$body'));
        id = job[1];
        body.clear();
      } else if (RegExp(r'^\S').hasMatch(line)) {
        break;
      } else {
        body.writeln(line);
      }
    }
    if (id != null) found.add((id, '$body'));
    return found;
  }

  test('the action installs the NDK Flutter builds with', () {
    final flutter = read('${flutterRoot().path}/packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt');
    final version = RegExp(r'val ndkVersion: String = "([0-9.]+)"').firstMatch(flutter)?[1];
    expect(version, isNotNull, reason: "Flutter's own NDK version");
    expect(read('android/app/build.gradle.kts'), contains('ndkVersion = flutter.ndkVersion'));
    expect(read(action), contains('version=$version\n'));
  });

  test('three tries, each one checked; the cache pinned, saved or only restored', () {
    final text = read(action);
    expect(text, contains('for try in 1 2 3; do'));
    expect(text, contains(r'grep -qx "Pkg.Revision = $VERSION" "$DIR/source.properties"'));
    expect(text, contains(r'"$DIR/toolchains/llvm/prebuilt/linux-x86_64/bin/clang" --version'));
    expect(text, contains(r'"$sdkmanager" --install "ndk;$VERSION" < /dev/null'));
    expect(
      text,
      contains("if: inputs.cache == 'save'\n      uses: actions/cache@55cc8345863c7cc4c66a329aec7e433d2d1c52a9 # v6.1.0"),
    );
    expect(
      text,
      contains(
        "if: inputs.cache == 'restore'\n      uses: actions/cache/restore@55cc8345863c7cc4c66a329aec7e433d2d1c52a9 # v6.1.0",
      ),
    );
    expect(
      RegExp(r'key: android-ndk-\$\{\{ runner\.os \}\}-\$\{\{ runner\.arch \}\}-\$\{\{ steps\.ndk\.outputs\.version \}\}')
          .allMatches(text),
      hasLength(2),
    );
  });

  test('every job that runs Gradle has the NDK first, with the cache its workflow may use', () {
    const cacheOf = {
      'ci.yaml': 'save',
      'emulator.yaml': 'restore',
      'pr-apk.yaml': 'restore',
    };
    final seen = <String>[];
    for (final file in Directory('.github/workflows').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (held.contains(name)) continue;
      for (final (id, body) in jobs(read(file.path))) {
        final gradle = RegExp(r'gradlew|flutter build (apk|appbundle)').firstMatch(body);
        if (gradle == null) continue;
        seen.add('$name $id');
        final ndk = RegExp(r'uses: \./(?:ci/)?\.github/actions/android-ndk\n\s+with:\n\s+cache: (\w+)\n').firstMatch(body);
        expect(ndk, isNotNull, reason: '$name $id: the NDK action');
        expect(ndk!.start, lessThan(gradle.start), reason: '$name $id: before Gradle');
        expect(ndk[1], cacheOf[name], reason: '$name $id: the cache it may use');
      }
    }
    expect(seen..sort(), [
      'ci.yaml apk',
      'ci.yaml trackers',
      'emulator.yaml emulator',
      'pr-apk.yaml apk',
    ]);
  });

  test('every download retries, as every one is checked', () {
    final files = [
      for (final f in Directory('.github').listSync(recursive: true))
        if (f is File && (f.path.endsWith('.yaml') || f.path.endsWith('.yml')) && !held.contains(f.uri.pathSegments.last))
          f.path,
    ];
    var downloads = 0;
    for (final path in files) {
      for (final curl in RegExp(r'curl [^\n]*').allMatches(read(path))) {
        downloads++;
        expect(curl[0], contains('--retry 3 --retry-all-errors'), reason: '$path: ${curl[0]}');
      }
    }
    expect(downloads, greaterThanOrEqualTo(3));
  });
}
