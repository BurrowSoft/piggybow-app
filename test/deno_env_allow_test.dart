import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every `deno run` step in the workflows lets its script read every
/// environment variable the script reads (--allow-env). Deno refuses a read
/// the step doesn't allow, even of a variable that isn't set, and the script
/// stops there: prod's logs check once failed that way, before reading
/// anything, when the script read TIP_LANG and its step didn't allow it.
///
/// A script's reads are its `Deno.env.get("X")` and `env("X")` calls, and
/// those of the local modules it imports. settings.ts reads ANON_KEY only to
/// enable and REGION only to set the region, so each of its steps is
/// checked for its own mode.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  final envRead = RegExp(
    r'Deno\.env\.get\("([A-Z_][A-Z0-9_]*)"\)|\benv\("([A-Z_][A-Z0-9_]*)"\)',
  );
  final localImport = RegExp(r'''from\s+"(\.{1,2}/[^"]+\.ts)"''');

  /// [script]'s reads, and those of the local modules it imports.
  Set<String> readsOf(String script, [Set<String>? seen]) {
    seen ??= {};
    final file = File(script).absolute.path;
    if (!seen.add(file) || !File(file).existsSync()) return {};
    final source = read(file);
    return {
      for (final m in envRead.allMatches(source)) m.group(1) ?? m.group(2)!,
      for (final m in localImport.allMatches(source))
        ...readsOf('${File(file).parent.path}/${m.group(1)}', seen),
    };
  }

  // settings.ts: the reads only one mode makes.
  const settings = 'supabase/scripts/settings.ts';
  const byMode = {
    'enable': {'ANON_KEY'},
    'region': {'REGION'},
  };
  final modeOnly = {for (final reads in byMode.values) ...reads};

  /// Each `deno run` in the workflows: its file, its script, the word after
  /// the script (settings.ts's mode) and what --allow-env lets it read.
  final step = RegExp(
    r'deno run([\s\S]*?)((?:supabase|tool)/[\w./-]+\.ts)( +[a-z]+)?',
  );
  final steps = [
    for (final f in Directory('.github/workflows')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.yaml')))
      for (final m in step.allMatches(read(f.path)))
        (
          workflow: f.uri.pathSegments.last,
          script: m.group(2)!,
          mode: m.group(3)?.trim(),
          allowed: (RegExp(r'--allow-env=([A-Z0-9_,]+)').firstMatch(m.group(1)!)?.group(1) ?? '')
              .split(',')
              .where((e) => e.isNotEmpty)
              .toSet(),
        ),
  ];

  test("each deno step allows every environment variable its script reads", () {
    expect(steps.length, greaterThanOrEqualTo(10), reason: 'the deno steps were found');
    for (final s in steps) {
      var reads = readsOf(s.script);
      expect(reads, isNotEmpty, reason: '${s.workflow}: ${s.script} reads its env');
      if (s.script == settings) {
        reads = {...reads.difference(modeOnly), ...?byMode[s.mode]};
      }
      expect(
        reads.difference(s.allowed),
        isEmpty,
        reason: '${s.workflow}: ${s.script} ${s.mode ?? ''} reads what its '
            '--allow-env (${s.allowed.join(',')}) does not allow',
      );
    }
  });

  test("settings.ts reads ANON_KEY only to enable and REGION only to set the "
      'region, as the check above assumes', () {
    final source = read(settings);
    expect(source, contains('const anon = what === "enable" ? Deno.env.get("ANON_KEY") ?? "" : "";'));
    expect(source, contains('what === "region"\n      ? await setRegion(ref, token, Deno.env.get("REGION"))'));
    expect(RegExp(r'Deno\.env\.get\("ANON_KEY"\)').allMatches(source), hasLength(1));
    expect(RegExp(r'Deno\.env\.get\("REGION"\)').allMatches(source), hasLength(1));
    // Each settings.ts step names its mode.
    for (final s in steps.where((s) => s.script == settings)) {
      expect(['region', 'enable', 'disable'], contains(s.mode), reason: s.workflow);
    }
  });

  test("prod's logs check may read TIP_LANG (every line when it's all, "
      'unset or empty)', () {
    final logs = steps.where(
      (s) => s.workflow == 'supabase-prod.yaml' && s.script == 'supabase/scripts/logs-check.ts',
    );
    expect(logs, hasLength(1));
    expect(logs.single.allowed, containsAll(['SINCE', 'UNTIL', 'TIP_LANG']));
  });
}
