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
        '      - "test/swift/**"\n'
        '      - "test/contracts/**"\n'
        '      - "test/fixtures/backup/**"\n'
        '      - "tool/release/**"\n'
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
    // The job's, then the Swift test step's, inside it.
    final timeout = valuesOf(wf, 'timeout-minutes').map(int.parse).toList();
    expect(timeout, hasLength(2));
    expect(timeout.first, inInclusiveRange(1, 60));
    expect(timeout.last, inInclusiveRange(1, timeout.first));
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
    // codemagic.yaml's, with the backup file built: on its native path, so
    // the size analysis can show it carries no Dart encryption.
    expect(
      defines(wf),
      {
        ...defines(cmCompile).difference({'--dart-define=BACKUP_FILE=false'}),
        '--dart-define=BACKUP_FILE=true',
      },
    );
    expect(defines(cmCompile), contains('--dart-define=BACKUP_FILE=false'));
    expect(defines(wf), contains('--dart-define=BACKUP_CRYPTO=native'));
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
      "the app's own libraries there and the backup's native path, so the "
      'check can be read; a search that errs fails', () {
    final compile = wf.indexOf('flutter build ios ');
    final known = wf.indexOf(r"if ! grep -rqF 'package:piggybow/' " r'"$dir"; then');
    final native = wf.indexOf(
      r"if ! grep -rqF 'package:piggybow/backup/backup_native.dart' "
      r'"$dir"; then',
    );
    final crypto = wf.indexOf(
      r"grep -rqF 'package:cryptography/' " r'"$dir" || status=$?',
    );
    final found = wf.indexOf(r'if [ "$status" -eq 0 ]; then');
    final erred = wf.indexOf(r'if [ "$status" -ne 1 ]; then');
    final clean = wf.indexOf('echo "package:cryptography: not in the binary"');
    expect(compile, greaterThan(0));
    expect(known, greaterThan(compile));
    expect(native, greaterThan(known));
    expect(crypto, greaterThan(native));
    expect(found, greaterThan(crypto));
    expect(erred, greaterThan(found));
    expect(clean, greaterThan(erred));
    // Each refusal ends the step.
    for (final at in [known, native, found, erred]) {
      expect(wf.substring(at, wf.indexOf('\n          fi\n', at)), contains('exit 1'));
    }
    expect(wf, contains(r'dir="$RUNNER_TEMP/code-size"'));
    expect(wf, contains(r'--code-size-directory="$RUNNER_TEMP/code-size"'));
  });

  test("before the build: the backup's Swift cryptography compiled from its "
      'own place, never a copy, and its vector test run', () {
    const core = 'ios/Runner/BackupCryptoCore.swift';
    const main = 'test/swift/backup_crypto_core_test.swift';
    expect(File(core).existsSync(), isTrue);
    expect(File(main).existsSync(), isTrue);
    final step = wf.indexOf("      - name: The backup's Swift cryptography against the vectors\n");
    final flutter = wf.indexOf('      - uses: ./ci/.github/actions/flutter\n');
    expect(step, greaterThan(0));
    expect(flutter, greaterThan(step));
    final block = wf.substring(step, flutter);
    expect(block, contains('xcrun swiftc -O -parse-as-library \\\n'));
    expect(block, contains('            $core $main \\\n'));
    expect(block, contains('-o "\$RUNNER_TEMP/backup-crypto-core-test"\n'));
    expect(block, contains('          "\$RUNNER_TEMP/backup-crypto-core-test"\n'));
    expect(block, contains('set -euo pipefail'));
    // Nothing copied, moved or linked anywhere in the workflow.
    for (final never in [RegExp(r'\bcp\b'), RegExp(r'\bmv\b'), RegExp(r'\bln\b')]) {
      expect(runBlocks(wf).where(never.hasMatch), isEmpty, reason: '$never');
    }
  });
}
