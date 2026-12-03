import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'helpers/workflows.dart';

/// A pull request that changes the app's Android code has that code
/// compiled before it merges. ci.yaml's trackers job runs whenever android/
/// changes (and on every master push and manual run), and it ends with the
/// widget logic's Kotlin unit tests: Gradle compiles the app's own Kotlin
/// (compileStagingDebugKotlin) before it can run them, so a reference to a
/// class that no longer exists fails there. The full debug APK is built on
/// master pushes (and on a pull request with the "apk" label, pr-apk.yaml).
void main() {
  final ci = File('.github/workflows/ci.yaml').readAsStringSync().replaceAll('\r\n', '\n');

  test('android/ counts as a change that starts the trackers job, and a push or a manual run always does', () {
    final changes = jobSection(ci, 'changes');
    expect(changes, contains("deps_in() { if echo \"\$1\" | grep -qE '^(android/|"));
    expect(changes, contains('echo "deps=\$(deps_in "\$files")" >> "\$GITHUB_OUTPUT"'));
    // Not a pull request (a master push, a train's manual run): everything.
    expect(changes, contains('echo "app=true" >> "\$GITHUB_OUTPUT"; echo "deps=true" >> "\$GITHUB_OUTPUT"; exit 0'));

    final trackers = jobSection(ci, 'trackers');
    expect(trackers, contains('    needs: changes\n'));
    expect(
      trackers,
      contains(
        "    if: \${{ !cancelled() && (needs.changes.result != 'success' || needs.changes.outputs.deps == 'true') }}\n",
      ),
    );
  });

  test("the trackers job compiles the app's Kotlin: the Kotlin unit tests, always run, never allowed to fail", () {
    final trackers = jobSection(ci, 'trackers');
    const name = '      - name: Widget logic (Kotlin unit tests)\n';
    final at = trackers.indexOf(name);
    expect(at, greaterThan(0), reason: 'the step is there');
    final rest = trackers.substring(at + name.length);
    final next = rest.indexOf('\n      - ');
    final step = next < 0 ? rest : rest.substring(0, next + 1);
    expect(step, contains('        working-directory: android\n'));
    expect(step, contains('        run: ./gradlew --no-daemon :app:testStagingDebugUnitTest'));
    for (final never in ['if:', 'continue-on-error']) {
      expect(step, isNot(contains(never)), reason: never);
    }
    // Nor the whole job: its failure fails the run.
    expect(trackers, isNot(contains('continue-on-error')), reason: 'the job itself');
    // And the unit tests are there to run (android/app/src/test).
    final kotlinTests = Directory('android/app/src/test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.kt'));
    expect(kotlinTests, isNotEmpty);
  });
}
