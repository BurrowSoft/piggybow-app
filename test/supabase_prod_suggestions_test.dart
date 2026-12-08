import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// The suggestions server reaches prod only with a deploy that names it
/// (.github/workflows/supabase-prod.yaml, input `suggestions`). Without it,
/// a deploy (a tips fix, say) runs the tips migrations (supabase/migrations)
/// and the tips checks, and nothing of the suggestions. The idle users'
/// deletion has one rule, in 20261128180000, which reads the suggestions
/// only while their table is there: no deploy, whole or stopped halfway,
/// leaves a 30-day rule over suggestion IDs. CI's server SQL job tests both
/// databases a deploy can leave (.github/workflows/ci.yaml).
void main() {
  final prod = File('.github/workflows/supabase-prod.yaml').readAsStringSync();
  final staging =
      File('.github/workflows/supabase-staging.yaml').readAsStringSync();
  final ci = File('.github/workflows/ci.yaml').readAsStringSync();
  final steps = workflowSteps(prod);
  final tips = sqlFiles('supabase/migrations');
  final suggestions = sqlFiles('supabase/migrations-suggestions');
  const idleRule = 'supabase/migrations/20261128180000_pig_tips_forget_idle.sql';
  const tipsChecks = [
    'supabase/checks/after-migrations.sql',
    'supabase/checks/after-migrations-calls.sql',
  ];
  const suggestionsChecks = [
    'supabase/checks/suggestions-after-migrations.sql',
    'supabase/checks/suggestions-calls.sql',
  ];
  final canRunBash = Platform.isLinux || Platform.isMacOS;

  /// Runs [script] with a fake [tool] that prints each argument on a line.
  ProcessResult withFake(String tool, String script, Map<String, String> env) {
    final bin = Directory.systemTemp.createTempSync('fake-$tool');
    addTearDown(() => bin.deleteSync(recursive: true));
    final fake = File('${bin.path}/$tool')
      ..writeAsStringSync('#!/bin/sh\n' r"printf '%s\n' " '"\$@"\n');
    Process.runSync('chmod', ['+x', fake.path]);
    return Process.runSync('bash', [
      '-c',
      script,
    ], environment: {'PATH': '${bin.path}:${Platform.environment['PATH']}', ...env});
  }

  test('suggestions: an input of its own, false unless the run names it', () {
    expect(
      prod,
      contains(
        '      suggestions:\n'
        '        description: "For deploy only: the suggestions server too, its migrations and checks"\n'
        '        type: boolean\n'
        '        default: false\n',
      ),
    );
    // As inputs.suggestions only: github.event.inputs has it as the string
    // "false", which counts as true.
    expect(prod, isNot(contains('github.event.inputs')));
  });

  test('suggestions: true goes with a deploy only, checked first', () {
    final only = steps.first;
    expect(only, startsWith('      - name: Suggestions go with a deploy only\n'));
    expect(ifOf(only), "inputs.suggestions && inputs.what != 'deploy'");
    expect(runBlocks(only).single, contains('exit 1'));
  });

  test('a deploy runs the suggestions migrations and checks only when it names them', () {
    final migrate = stepNamed(steps, 'The migrations, through the Management API');
    expect(ifOf(migrate), "inputs.what == 'deploy'");
    expect(migrate, contains(r'SUGGESTIONS: ${{ inputs.suggestions }}' '\n'));
    final script = runBlocks(migrate).single;
    expect(script, contains(r'if [ "${#more[@]}" -eq 0 ]; then'));
    expect(tips, isNotEmpty);
    expect(suggestions, isNotEmpty);
  });

  test('the deploy step, run: the files and checks it sends, by the input', () {
    final script = runBlocks(stepNamed(steps, 'The migrations, through the Management API')).single;
    expect(tips, isNotEmpty);
    expect(suggestions, isNotEmpty);
    List<String> sent(ProcessResult r) {
      final lines = (r.stdout as String).trim().split('\n');
      return lines.sublist(lines.indexOf('supabase/scripts/sql.ts') + 1);
    }

    final without = withFake('deno', script, {'SUGGESTIONS': 'false'});
    expect(without.exitCode, 0, reason: '${without.stderr}');
    expect(sent(without), [...tips, ...tips, ...tipsChecks]);
    final named = withFake('deno', script, {'SUGGESTIONS': 'true'});
    expect(named.exitCode, 0, reason: '${named.stderr}');
    expect(sent(named), [
      ...tips,
      ...suggestions,
      ...tips,
      ...suggestions,
      ...tipsChecks,
      ...suggestionsChecks,
    ]);
    for (final bad in ['', 'True', 'yes', '1', 'false ']) {
      final r = withFake('deno', script, {'SUGGESTIONS': bad});
      expect(r.exitCode, isNot(0), reason: "'$bad'");
      expect(r.stdout, isNot(contains('supabase/scripts/sql.ts')), reason: "'$bad' runs nothing");
    }
  }, skip: canRunBash ? false : 'needs bash');

  test('no step reaches the suggestions without reading the input', () {
    for (final s in steps) {
      if (!runBlocks(s).join('\n').contains('suggestion')) continue;
      expect(s, contains('inputs.suggestions'), reason: s.split('\n').first);
    }
    // A function besides pig-tip goes only with a deploy that names them.
    for (final s in steps) {
      final names = {
        for (final m in RegExp(r'supabase functions deploy (\S+)').allMatches(s)) m[1]!,
      }..remove('pig-tip');
      if (names.isEmpty) continue;
      expect(ifOf(s), contains('&& inputs.suggestions'), reason: '$names');
      expect(ifOf(s), isNot(contains('!inputs.suggestions')), reason: '$names');
    }
  });

  test('the tips migrations and checks never need the suggestions; the one idle rule reads them while they are there', () {
    for (final f in [...tips, ...tipsChecks]) {
      if (f == idleRule) continue;
      expect(sqlCode(f), isNot(contains('suggestion')), reason: f);
      // Nor the admin function's bad-key limit, which is the suggestions
      // server's.
      expect(sqlCode(f), isNot(contains('admin_')), reason: f);
      expect(sqlCode(f), isNot(contains('admin-key-failures')), reason: f);
    }
    // No other SQL under supabase/ (a rollback's included) makes the rule:
    // a second text could leave another rule live.
    expect(suggestions, isNotEmpty);
    final makes = RegExp(r'create\s+(or\s+replace\s+)?function\s+public\.tips_forget_idle\b');
    final elsewhere = [
      for (final f in Directory('supabase').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.sql')) f.path.replaceAll(r'\', '/'),
    ]..removeWhere((f) => f.startsWith('supabase/tests/') || f == idleRule);
    expect(elsewhere, isNotEmpty);
    for (final f in elsewhere) {
      expect(makes.hasMatch(sqlCode(f)), isFalse, reason: f);
    }
    expect(makes.allMatches(sqlCode(idleRule)), hasLength(1));
    final rule = sqlCode(idleRule);
    expect(
      rule,
      contains(
        "  if to_regclass('public.suggestions') is null then\n"
        '    execute tips_idle using today;\n'
        '  else\n'
        '    execute tips_idle || suggestions_idle using today;\n'
        '  end if;\n',
      ),
    );
    // Two fixed strings; today goes in as $1, and nothing else does.
    expect('execute'.allMatches(rule), hasLength(2));
    expect(rule, contains(r'  tips_idle constant text := $q$'));
    expect(rule, contains(r'  suggestions_idle constant text := $q$'));
    expect('public.suggestions'.allMatches(rule), hasLength(2));
    expect(rule, isNot(contains('format(')));
    expect(rule, isNot(contains('quote_')));
  });

  test('the tips cron files schedule the tips jobs only; the sweep comes with the suggestions', () {
    final schedule = RegExp(r"cron\.schedule\(\s*'([^']+)'");
    Set<String> jobs(List<String> files) => {
      for (final f in files.where((f) => f.endsWith('_cron.sql')))
        for (final m in schedule.allMatches(sqlCode(f))) m[1]!,
    };
    expect(jobs(tips), {'pig-tips-clean-up', 'pig-tips-forget-idle'});
    expect(jobs(suggestions), {'admin-key-failures-sweep'});
  });

  test("the bad-key limit's rollback is plain SQL, for the Management API", () {
    final lines = File('supabase/rollback/admin_key_failures.sql').readAsLinesSync();
    final code = lines.where((l) => l.trim().isNotEmpty && !l.startsWith('--')).toList();
    expect(code, [
      "select cron.unschedule(jobid) from cron.job where jobname = 'admin-key-failures-sweep';",
      'drop function if exists public.admin_key_failures_sweep();',
      'drop function if exists public.admin_bad_key(text);',
      'drop table if exists public.admin_key_failures;',
    ]);
  });

  test('a migration that has run in prod changes only on purpose, with its pin', () {
    expect(
      prod,
      contains(
        '# Every prod deploy re-runs every migration file. A file that has run in\n'
        '# prod changes only on purpose: in its own commit, with its sha256 pin\n'
        '# (test/supabase_prod_suggestions_test.dart) updated in that same commit,\n'
        '# and a reviewer reading the old and the new behaviour.\n',
      ),
    );
    const ranInProd = {
      '20261128140000_pig_tips.sql': [
        7740,
        '2eaae0f6039e340034bcb26c37fb40fb80b230cf79f765d43c915b1fcccdd4df',
      ],
      '20261128150000_pig_tips_cron.sql': [
        1270,
        '1ad3f7d709525ecdb14e420da8ad1ff58c1687d16b1d280656499c1d920f0d4c',
      ],
      '20261128180000_pig_tips_forget_idle.sql': [
        2535,
        '0503629fc611afde048e2ee658aa1c1f298d431dedfc6a26d7ac31e852480420',
      ],
      '20261128180100_pig_tips_forget_idle_cron.sql': [
        634,
        'd6f2543f3ffa25dfeb90eab800e4e3f45cbc42c2d5fa08cce3453fdce885f493',
      ],
      '20261128193000_pig_tips_service_role_read.sql': [
        833,
        'ee8f5018fa417753371cd4bbf43efb3682b8e7836f85300ff173be214688c814',
      ],
    };
    for (final e in ranInProd.entries) {
      final bytes = File('supabase/migrations/${e.key}').readAsBytesSync();
      expect([bytes.length, sha256.convert(bytes).toString()], e.value, reason: e.key);
    }
  });

  final ciSteps = workflowSteps(ci);
  String ciAll() => stepNamed(ciSteps, 'All the migrations without pg_cron, twice, then the tests and checks');
  String ciAlone() => stepNamed(
    ciSteps,
    'The tips migrations alone without pg_cron, twice, then the tests and checks',
  );

  test('CI tests both databases a deploy can leave, the deploy checks included', () {
    expect(ciAll(), contains('supabase/migrations-suggestions/*.sql'));
    final alone = ciAlone();
    expect(ifOf(alone), r'${{ !cancelled() }}');
    expect(alone, contains('          PGDATABASE: tips_only\n'));
    expect(alone, isNot(contains('migrations-suggestions')));
  });

  test("CI's two steps, run: the files each gives psql", () {
    final all = ciAll();
    final alone = ciAlone();
    expect(tips, isNotEmpty);
    expect(suggestions, isNotEmpty);
    List<String> files(String step) {
      final r = withFake('psql', runBlocks(step).single, {});
      expect(r.exitCode, 0, reason: '${r.stderr}');
      final args = (r.stdout as String).split('\n');
      return [
        for (var i = 0; i < args.length - 1; i++)
          if (args[i] == '-f') args[i + 1],
      ];
    }

    bool noCron(String f) => !f.endsWith('_cron.sql');
    final tipsHere = tips.where(noCron).toList();
    final suggestionsHere = suggestions.where(noCron).toList();
    expect(files(all), [
      'supabase/tests/stubs.sql',
      ...tipsHere,
      ...suggestionsHere,
      ...tipsHere,
      ...suggestionsHere,
      'supabase/tests/pig_tips_test.sql',
      'supabase/tests/forget_idle_test.sql',
      'supabase/tests/forget_idle_suggestions_test.sql',
      'supabase/tests/suggestions_test.sql',
      'supabase/tests/admin_key_failures_test.sql',
      'supabase/tests/cron_jobs_stub.sql',
      'supabase/tests/cron_jobs_stub_suggestions.sql',
      ...tipsChecks,
      ...suggestionsChecks,
      'supabase/tests/admin_key_failures_rollback_test.sql',
    ]);
    expect(files(alone), [
      'supabase/tests/stubs.sql',
      ...tipsHere,
      ...tipsHere,
      'supabase/tests/pig_tips_test.sql',
      'supabase/tests/forget_idle_test.sql',
      'supabase/tests/tips_only_test.sql',
      'supabase/tests/cron_jobs_stub.sql',
      ...tipsChecks,
    ]);
  }, skip: canRunBash ? false : 'needs bash');

  test('staging always has all of it', () {
    expect(
      staging,
      contains(
        '          --allow-read=supabase/migrations,supabase/migrations-suggestions,supabase/checks\n'
        '          --allow-env=SUPABASE_DEPLOY_TOKEN,PROJECT_REF\n'
        '          supabase/scripts/sql.ts supabase/migrations/*.sql supabase/migrations-suggestions/*.sql\n'
        '          supabase/migrations/*.sql supabase/migrations-suggestions/*.sql\n'
        '          supabase/checks/after-migrations.sql supabase/checks/after-migrations-calls.sql\n'
        '          supabase/checks/suggestions-after-migrations.sql supabase/checks/suggestions-calls.sql\n',
      ),
    );
  });
}

/// The .sql files in [dir], by name, as paths from the repository's root.
List<String> sqlFiles(String dir) {
  final d = Directory(dir);
  if (!d.existsSync()) return [];
  return [
    for (final f in d.listSync().whereType<File>())
      if (f.path.endsWith('.sql')) '$dir/${f.uri.pathSegments.last}',
  ]..sort();
}

/// [path]'s SQL without its `--` comments.
String sqlCode(String path) => File(path)
    .readAsLinesSync()
    .map((l) => l.contains('--') ? l.substring(0, l.indexOf('--')) : l)
    .join('\n');

/// A workflow's steps (at the usual six-space indent), each as its text.
List<String> workflowSteps(String yaml) {
  final steps = <String>[];
  StringBuffer? step;
  for (final line in yaml.split('\n')) {
    if (line.startsWith('      - ')) {
      if (step != null) steps.add(step.toString());
      step = StringBuffer()..writeln(line);
    } else if (step != null) {
      final indent = line.length - line.trimLeft().length;
      if (line.trim().isNotEmpty && indent <= 6) {
        steps.add(step.toString());
        step = null;
      } else {
        step.writeln(line);
      }
    }
  }
  if (step != null) steps.add(step.toString());
  return steps;
}

/// The step called [name].
String stepNamed(List<String> steps, String name) =>
    steps.singleWhere((s) => s.startsWith('      - name: $name\n'));

/// A step's `if:`, or null.
String? ifOf(String step) =>
    RegExp(r'^        if: (.*)$', multiLine: true).firstMatch(step)?.group(1);

/// The bodies of a workflow's `run:` steps, block or one-line.
List<String> runBlocks(String yaml) {
  final lines = yaml.split('\n');
  final blocks = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final m = RegExp(r'^(\s*)(- )?run: ?(.*)$').firstMatch(lines[i]);
    if (m == null) continue;
    final indent = m.group(1)!.length + (m.group(2)?.length ?? 0);
    final rest = m.group(3)!;
    if (rest.isNotEmpty && rest != '|' && rest != '>' && rest != '>-') {
      blocks.add(rest);
      continue;
    }
    final body = <String>[];
    for (var j = i + 1; j < lines.length; j++) {
      final l = lines[j];
      if (l.trim().isNotEmpty && l.length - l.trimLeft().length <= indent) {
        break;
      }
      body.add(l);
    }
    blocks.add(body.join('\n'));
  }
  return blocks;
}
