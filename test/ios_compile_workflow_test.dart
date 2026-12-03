import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'helpers/workflows.dart';

/// ios-compile.yaml: the iPhone app compiled, unsigned, on a standard macOS
/// runner, the same build as codemagic.yaml's ios-compile. It reads no
/// secret, signs and uploads nothing, and fails if the size analysis shows
/// Dart encryption in the binary. There's no Mac here: these read the files.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');
  final wf = read('.github/workflows/ios-compile.yaml');
  final codemagic = read('codemagic.yaml');
  final cmCompile = RegExp(r'\n  ios-compile:\n([\s\S]*?)(?=\n  [\w-]+:\n|$)')
      .firstMatch(codemagic)!
      .group(1)!;

  test('runs on a PR that touches the iPhone build or its Dart, and by hand; '
      'nothing else starts it', () {
    final on = wf.substring(wf.indexOf('\non:\n'), wf.indexOf('\npermissions:'));
    expect(
      on,
      contains(
        '  pull_request:\n'
        '    paths:\n'
        '      - "ios/**"\n'
        '      - "lib/**"\n'
        '      - pubspec.yaml\n'
        '      - pubspec.lock\n'
        '      - ".github/actions/flutter/**"\n'
        '      - .github/workflows/ios-compile.yaml\n',
      ),
    );
    expect(on, contains('  workflow_dispatch:\n    inputs:\n      sha:\n'));
    expect(
      RegExp(r'^  ([a-z_]+):$', multiLine: true)
          .allMatches(on)
          .map((m) => m.group(1))
          .toList(),
      ['pull_request', 'workflow_dispatch'],
    );
  });

  test('reads no secret, runs in no environment, and uploads, signs or '
      'publishes nothing', () {
    for (final never in [
      'secrets.',
      'GITHUB_TOKEN',
      'environment:',
      'upload-artifact',
      'gh ',
      'CODE_SIGN',
      'ios_signing',
      'build ipa',
      'xcodebuild -exportArchive',
      'altool',
      'notarytool',
    ]) {
      expect(wf, isNot(contains(never)), reason: never);
    }
    expect(wf, contains('\npermissions:\n  contents: read\n'));
  });

  test('a standard macOS runner, with a time limit', () {
    // Larger runners are billed even for a public repository.
    expect(valuesOf(wf, 'runs-on'), ['macos-26']);
    final timeout = valuesOf(wf, 'timeout-minutes');
    expect(timeout, hasLength(1));
    expect(int.parse(timeout.single), inInclusiveRange(1, 60));
  });

  test("the same build as codemagic.yaml's ios-compile: its Xcode, the prod "
      'flavor, the same defines', () {
    final xcode = RegExp(r'xcode: "([0-9.]+)"').firstMatch(cmCompile)!.group(1);
    expect(
      wf,
      contains(
        'DEVELOPER_DIR: /Applications/Xcode_$xcode.app/Contents/Developer\n',
      ),
    );
    expect(wf, contains('flutter build ios --release --no-codesign --flavor prod'));
    Set<String> defines(String s) => RegExp(r'--dart-define(?:-from-file)?=\S+')
        .allMatches(s)
        .map((m) => m.group(0)!)
        .toSet();
    expect(defines(wf), defines(cmCompile));
    expect(defines(wf), contains('--dart-define=BACKUP_FILE=false'));
    expect(wf, contains('--analyze-size --code-size-directory='));
    // The Xcode and the SDK used, in the log.
    expect(wf, contains('xcodebuild -version'));
  });

  test('the sha reaches the shell only as env, and only a full sha (or '
      'nothing) gets through', () {
    for (final block in runBlocks(wf)) {
      expect(block, isNot(contains(r'${{')), reason: block);
    }
    expect(wf, contains(r'SHA: ${{ inputs.sha }}'));
    expect(
      wf,
      contains(r'if [ -n "$SHA" ] && ! [[ "$SHA" =~ ^[0-9a-f]{40}$ ]]; then'),
    );
    expect(wf, contains(r'ref: ${{ steps.in.outputs.sha }}'));
  });

  test('after the compile: no package:cryptography in the size analysis, and '
      "the app's own libraries there, so the check can be read; a search "
      'that errs fails', () {
    final compile = wf.indexOf('flutter build ios ');
    final known = wf.indexOf(r"if ! grep -rqF 'package:piggybow/' " r'"$dir"; then');
    final crypto = wf.indexOf(
      r"grep -rqF 'package:cryptography/' " r'"$dir" || status=$?',
    );
    final found = wf.indexOf(r'if [ "$status" -eq 0 ]; then');
    final erred = wf.indexOf(r'if [ "$status" -ne 1 ]; then');
    final clean = wf.indexOf('echo "package:cryptography: not in the binary"');
    expect(compile, greaterThan(0));
    expect(known, greaterThan(compile));
    expect(crypto, greaterThan(known));
    expect(found, greaterThan(crypto));
    expect(erred, greaterThan(found));
    expect(clean, greaterThan(erred));
    // Each refusal ends the step.
    for (final at in [found, erred]) {
      expect(wf.substring(at, wf.indexOf('\n          fi\n', at)), contains('exit 1'));
    }
    expect(wf, contains(r'dir="$RUNNER_TEMP/code-size"'));
    expect(wf, contains(r'--code-size-directory="$RUNNER_TEMP/code-size"'));
  });
}
