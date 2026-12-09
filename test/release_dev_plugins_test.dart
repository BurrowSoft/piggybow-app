import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Flutter links every plugin into the iPhone app, dev dependencies included
/// (Android leaves them out of release builds itself). So every iPhone build
/// drops the dev dependencies before `flutter build` and checks the app for
/// them after, and the Android store build checks its AAB. These read the
/// files: the scripts run on the build machines.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');
  const drop = 'bash tool/release/drop_dev_dependencies.sh';
  const checkIos = 'bash tool/release/check_no_dev_plugins_ios.sh';
  const checkAndroid = 'bash tool/release/check_no_dev_plugins_android.sh';

  /// The positions of [steps] in [text], each found after the one before;
  /// -1 for one that isn't there in that order.
  List<int> inOrder(String text, List<String> steps) {
    final at = <int>[];
    var from = 0;
    for (final step in steps) {
      final i = text.indexOf(step, from);
      at.add(i);
      if (i < 0) break;
      from = i + step.length;
    }
    return at;
  }

  test('the scripts are there', () {
    for (final s in [
      'drop_dev_dependencies.sh',
      'check_no_dev_plugins_ios.sh',
      'check_no_dev_plugins_android.sh',
    ]) {
      expect(File('tool/release/$s').existsSync(), isTrue, reason: s);
    }
  });

  test('integration_test is a dev dependency, never an app one', () {
    final pubspec = read('pubspec.yaml');
    final deps = RegExp(r'\ndependencies:\n([\s\S]*?)\n(?=\S)')
        .firstMatch(pubspec)!
        .group(1)!;
    final dev = RegExp(r'\ndev_dependencies:\n([\s\S]*?)\n(?=\S)')
        .firstMatch(pubspec)!
        .group(1)!;
    expect(deps, isNot(contains('integration_test')));
    expect(dev, contains('\n  integration_test:\n'));
  });

  group('codemagic.yaml', () {
    final codemagic = read('codemagic.yaml');
    String workflow(String name) =>
        RegExp('\\n  $name:\\n([\\s\\S]*?)(?=\\n  [\\w-]+:\\n|\$)')
            .firstMatch(codemagic)!
            .group(1)!;
    const archive =
        'build/ios/archive/Runner.xcarchive/Products/Applications/Runner.app';
    for (final (name, build, app) in [
      ('ios-staging', 'flutter build ipa --release', archive),
      ('ios-release', 'flutter build ipa --release', archive),
      ('ios-compile', 'flutter build ios --release', 'build/ios/iphoneos/Runner.app'),
    ]) {
      test('$name: packages, then the dev dependencies dropped, the build, '
          'and the app checked', () {
        final w = workflow(name);
        final at = inOrder(w, [
          '        script: flutter pub get\n',
          '        script: $drop\n',
          build,
          '        script: $checkIos $app\n',
          '    artifacts:\n',
        ]);
        expect(at, everyElement(greaterThanOrEqualTo(0)), reason: '$at');
        expect(drop.allMatches(w), hasLength(1));
        expect(checkIos.allMatches(w), hasLength(1));
      });
    }
  });

  test('ios-compile.yaml: the same, and a change to the scripts compiles', () {
    final wf = read('.github/workflows/ios-compile.yaml');
    final at = inOrder(wf, [
      '      - run: flutter pub get --enforce-lockfile\n',
      '        run: $drop\n',
      'flutter build ios --release --no-codesign',
      '        run: $checkIos build/ios/iphoneos/Runner.app\n',
    ]);
    expect(at, everyElement(greaterThanOrEqualTo(0)), reason: '$at');
    expect(wf, contains('      - "tool/release/**"\n'));
  });

  test('release-aab.yaml: the AAB checked against its R8 mapping, after the '
      'build', () {
    final wf = read('.github/workflows/release-aab.yaml');
    const mapping = 'build/app/outputs/mapping/prodRelease/mapping.txt';
    final at = inOrder(wf, [
      'flutter build appbundle --release',
      '        run: $checkAndroid $mapping\n',
      '      - uses: actions/upload-artifact@',
    ]);
    expect(at, everyElement(greaterThanOrEqualTo(0)), reason: '$at');
    // Android keeps its dev dependencies for the build: Flutter leaves the
    // plugins out itself, which is what the check reads.
    expect(wf, isNot(contains(drop)));
  });

  test('the test, screenshot and emulator builds keep their dev dependencies',
      () {
    for (final f in Directory('.github/workflows').listSync()) {
      final name = f.uri.pathSegments.last;
      if (name == 'ios-compile.yaml') continue;
      expect(read(f.path), isNot(contains('drop_dev_dependencies')), reason: name);
    }
  });
}
