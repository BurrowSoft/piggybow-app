import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'helpers/workflows.dart';

/// The App Store screenshots workflow (.github/workflows/store-shots.yaml):
/// manual, read-only, no secrets. It renders only the store-shots test, which
/// every other run skips, on the goldens' runner and Flutter, and uploads
/// only the PNGs, for 3 days, after a guard.
void main() {
  final wf = File('.github/workflows/store-shots.yaml').readAsStringSync();
  final goldens = File('.github/workflows/goldens.yaml').readAsStringSync();
  final ci = File('.github/workflows/ci.yaml').readAsStringSync();

  test('manual only; read-only; no secrets; one render at a time', () {
    expect(wf, contains('\non:\n  workflow_dispatch:\n'));
    for (final trigger in [
      'pull_request',
      'push:',
      'schedule:',
      'workflow_run',
      'workflow_call',
      'repository_dispatch',
    ]) {
      expect(wf, isNot(contains(trigger)), reason: trigger);
    }
    expect(wf, contains('\npermissions:\n  contents: read\n'));
    expect(wf, isNot(contains(': write')));
    expect(wf, isNot(contains('secrets.')));
    // The commit rendered, and at ci/ only this workflow's own
    // .github/actions/, for its Flutter action; neither keeps credentials.
    expect('uses: actions/checkout@'.allMatches(wf), hasLength(2));
    expect('persist-credentials: false'.allMatches(wf), hasLength(2));
    expect(
      wf,
      contains(
        '          path: ci\n'
        '          sparse-checkout: .github/actions/\n'
        '          sparse-checkout-cone-mode: false\n',
      ),
    );
    // Job-level: a run joins the group only when its job runs.
    expect(
      wf,
      contains(
        '\n    concurrency:\n      group: store-shots\n'
        '      cancel-in-progress: false\n',
      ),
    );
    expect(wf, isNot(contains('\nconcurrency:')));
  });

  test("rendered on the goldens' runner and Flutter", () {
    final runner = valuesOf(wf, 'runs-on');
    expect(runner, hasLength(1));
    expect(valuesOf(goldens, 'runs-on'), runner);
    expect([
      for (final u in valuesOf(wf, 'uses'))
        if (u.endsWith('.github/actions/flutter')) u,
    ], ['./ci/.github/actions/flutter']);
    expect(wf, isNot(contains('flutter-version:')));
  });

  test('the ref reaches the shell only as env, and is checked', () {
    final blocks = runBlocks(wf);
    expect(blocks.length, greaterThanOrEqualTo(5), reason: 'run steps found');
    for (final block in blocks) {
      expect(block, isNot(contains(r'${{')), reason: block);
    }
    final inputs = RegExp(
      r'^.*\$\{\{ inputs\..*$',
      multiLine: true,
    ).allMatches(wf).map((m) => m.group(0)!.trim()).toList();
    expect(inputs, [r'REF: ${{ inputs.ref }}']);
    expect(
      wf,
      contains(r'[[ "$REF" =~ ^[A-Za-z0-9._/-]{1,100}$ && "$REF" != *..* ]]'),
    );
    expect(wf, contains(r'ref: ${{ steps.in.outputs.ref }}'));
  });

  test('the store-shots test alone, with its skip lifted only here', () {
    final render = wf.indexOf('- name: Render the screenshots');
    expect(render, greaterThan(0));
    final step = wf.substring(render, wf.indexOf('\n      - ', render));
    expect(
      step,
      contains('flutter test test/store/app_store_shots_test.dart'),
    );
    expect(step, contains('--tags store-shots --run-skipped'));
    expect('flutter test'.allMatches(wf), hasLength(1));
    // Every other run skips the tag, CI's and the goldens' included.
    expect(
      File('dart_test.yaml').readAsStringSync(),
      contains('\n  store-shots:\n    skip: '),
    );
    expect(ci, isNot(contains('--run-skipped')));
    expect(goldens, isNot(contains('--run-skipped')));
    // Every test under test/store/ carries the tag.
    final files = [
      for (final f in Directory('test/store').listSync(recursive: true))
        if (f is File && f.path.endsWith('_test.dart')) f,
    ];
    expect(files, isNotEmpty);
    for (final f in files) {
      expect(
        f.readAsStringSync(),
        contains("@Tags(['store-shots'])"),
        reason: f.path,
      );
    }
  });

  test('only the PNGs leave, for 3 days, after the guard', () {
    final guard = wf.indexOf('- name: Only the PNGs');
    final upload = wf.indexOf('uses: actions/upload-artifact@');
    expect(guard, greaterThan(wf.indexOf('- name: Render the screenshots')));
    expect(upload, greaterThan(guard));
    expect('actions/upload-artifact'.allMatches(wf), hasLength(1));
    final check = wf.substring(guard, upload);
    expect(check, contains('-type l'));
    expect(check, contains(r'! -path "$dir/*.png"'));
    expect(check, contains('89504e470d0a1a0a'));
    final step = wf.substring(upload);
    expect(step, contains("steps.guard.outcome == 'success'"));
    expect(
      step,
      contains(
        r'name: app-store-shots-${{ steps.src.outputs.sha }}-'
        r'${{ github.run_attempt }}',
      ),
    );
    expect(step, contains('path: build/store-shots\n'));
    expect(step, contains('retention-days: 3\n'));
    expect(step, contains('if-no-files-found: error'));
  });
}
