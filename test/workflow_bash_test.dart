import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every shell step in the workflows and the composite actions, and every
/// shell script, parses: `bash -n` on each, with GitHub's `${{ … }}` filled
/// in first, as GitHub does before bash sees the step. A step that doesn't
/// parse fails its run in a second; and a step that only runs on dispatch
/// (the emulator's) is never run by a pull request's CI otherwise.
void main() {
  int indentOf(String line) => line.length - line.trimLeft().length;

  /// The `shell:` of the step whose `run:` is on line [run] (its key at
  /// column [key]), when it has one: a key of the same step, before or
  /// after `run:`.
  String? shellOf(List<String> lines, int run, int key) {
    var start = run;
    while (start >= 0) {
      final line = lines[start];
      if (line.trim().isNotEmpty && indentOf(line) == key - 2 && line.trimLeft().startsWith('- ')) break;
      if (line.trim().isNotEmpty && indentOf(line) < key - 2) return null;
      start--;
    }
    if (start < 0) return null;
    for (var j = start; j < lines.length; j++) {
      final line = lines[j];
      if (j > start && line.trim().isNotEmpty && indentOf(line) <= key - 2) break;
      final shell = RegExp(r'^\s*(?:-\s+)?shell:\s*(\S+)').firstMatch(line);
      if (shell != null && line.indexOf('shell:') == key) return shell[1];
    }
    return null;
  }

  /// A folded (`>`) block as YAML reads it: lines joined by a space, a
  /// blank line a line break, a more-indented line kept on its own.
  String fold(List<String> lines) {
    final out = StringBuffer();
    var previous = '';
    for (final line in lines) {
      if (line.isEmpty) {
        out.write('\n');
        previous = '';
        continue;
      }
      final indented = line.startsWith(' ') || line.startsWith('\t');
      if (previous == 'text' && !indented) {
        out.write(' ');
      } else if (previous.isNotEmpty) {
        out.write('\n');
      }
      out.write(line);
      previous = indented ? 'indented' : 'text';
    }
    return '$out';
  }

  /// Each `run:` step in [yaml] that bash runs (no `shell:`, or bash or sh):
  /// the line its key is on, and its script.
  List<(int, String)> runSteps(String yaml) {
    final lines = yaml.replaceAll('\r\n', '\n').split('\n');
    final steps = <(int, String)>[];
    for (var i = 0; i < lines.length; i++) {
      final match = RegExp(r'^\s*(?:-\s+)?run:\s*(.*)$').firstMatch(lines[i]);
      if (match == null) continue;
      final key = lines[i].indexOf('run:');
      if (shellOf(lines, i, key) case final shell? when !RegExp(r'^(bash|sh)\b').hasMatch(shell)) continue;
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
        final unindented = [for (final line in body) line.length >= indent ? line.substring(indent) : line];
        script = rest.startsWith('>') ? fold(unindented) : unindented.join('\n');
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
