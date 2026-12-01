import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every shell step in the workflows and the composite actions, and every
/// shell script, parses: `bash -n` on each, with GitHub's `${{ … }}` filled
/// in first, as GitHub does before bash sees the step. A step that doesn't
/// parse fails its run in a second; and a step that only runs on dispatch
/// (the emulator's) is never run by a pull request's CI otherwise.
void main() {
  /// Each `run:` step in [yaml]: the line its key is on, and its script.
  List<(int, String)> runSteps(String yaml) {
    final lines = yaml.replaceAll('\r\n', '\n').split('\n');
    final steps = <(int, String)>[];
    for (var i = 0; i < lines.length; i++) {
      final match = RegExp(r'^\s*(?:-\s+)?run:\s*(.*)$').firstMatch(lines[i]);
      if (match == null) continue;
      final key = lines[i].indexOf('run:');
      final rest = match[1]!;
      var script = rest;
      if (RegExp(r'^[|>][-+]?\s*$').hasMatch(rest)) {
        final body = <String>[];
        for (var j = i + 1; j < lines.length; j++) {
          final line = lines[j];
          if (line.trim().isEmpty) {
            body.add('');
            continue;
          }
          if (line.length - line.trimLeft().length <= key) break;
          body.add(line);
        }
        final indents = [
          for (final line in body)
            if (line.trim().isNotEmpty) line.length - line.trimLeft().length,
        ];
        final indent = indents.isEmpty ? 0 : indents.reduce((a, b) => a < b ? a : b);
        script = [for (final line in body) line.length >= indent ? line.substring(indent) : line].join('\n');
      }
      steps.add((i + 1, script.replaceAll(RegExp(r'\$\{\{[^}]*\}\}'), 'X')));
    }
    return steps;
  }

  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('workflow_bash_test'));
  tearDown(() => temp.deleteSync(recursive: true));

  var scripts = 0;

  /// bash's complaint about [script], or null when it parses.
  String? parseError(String script) {
    final file = File('${temp.path}/step${++scripts}.sh')..writeAsStringSync(script);
    final result = Process.runSync('bash', ['-n', file.path]);
    return result.exitCode == 0 ? null : '${result.stderr}'.trim();
  }

  test('the reader finds a step that does not parse: an apostrophe in a double-quoted default', () {
    const yaml = '''
jobs:
  rows:
    steps:
      - name: Inputs
        run: |
          echo "ram \${RAM_SIZE:-the profile's own}"
      - name: Fine
        run: echo "ram \${RAM_SIZE:-the device profile default}"
''';
    final steps = runSteps(yaml);
    expect([for (final (line, _) in steps) line], [5, 8]);
    expect(parseError(steps.first.$2), contains('unexpected EOF'));
    expect(parseError(steps.last.$2), isNull);
  });

  test("a step in another shell isn't bash's to read", () {
    const yaml = '''
jobs:
  other:
    steps:
      - name: PowerShell
        shell: pwsh
        run: |
          if (\$env:X) { Write-Host "x" }
      - shell: python
        run: print("hi")
      - name: Bash
        shell: bash
        run: echo ok
''';
    expect([for (final (line, _) in runSteps(yaml)) line], [12]);
  });

  test('a folded block is read as YAML reads it: its lines joined', () {
    const yaml = '''
jobs:
  folded:
    steps:
      - run: >
          echo hello
          | tr h j
''';
    final steps = runSteps(yaml);
    expect(steps.single.$2.trim(), 'echo hello | tr h j');
    expect(parseError(steps.single.$2), isNull);
  });

  test('every run step in the workflows and the composite actions parses', () {
    final files = [
      for (final f in Directory('.github/workflows').listSync())
        if (f.path.endsWith('.yaml') || f.path.endsWith('.yml')) f.path,
      for (final d in Directory('.github/actions').listSync())
        if (d is Directory) '${d.path}/action.yml',
    ]..sort();
    final bad = <String>[];
    var count = 0;
    for (final f in files) {
      for (final (line, script) in runSteps(File(f).readAsStringSync())) {
        count++;
        if (parseError(script) case final error?) bad.add('$f:$line: $error');
      }
    }
    expect(count, greaterThan(50), reason: 'the steps were found');
    expect(bad, isEmpty);
  });

  test('every shell script parses', () {
    final shells = [
      for (final f in Directory('tool').listSync(recursive: true))
        if (f is File && f.path.endsWith('.sh')) f.path,
    ];
    expect(shells, isNotEmpty);
    for (final path in shells) {
      final result = Process.runSync('bash', ['-n', path]);
      expect(result.exitCode, 0, reason: '$path: ${result.stderr}');
    }
  });
}
