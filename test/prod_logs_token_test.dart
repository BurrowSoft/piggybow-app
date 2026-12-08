import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Prod's logs check reads with its own read-only token (logs and functions
/// read, this project only), never the deploy token; and that token goes to
/// the logs step alone, never to a step that deploys or changes settings.
void main() {
  final workflow = File('.github/workflows/supabase-prod.yaml')
      .readAsStringSync()
      .replaceAll('\r\n', '\n');

  /// Each step's text, from its `- name:` line to the next one.
  final steps = workflow
      .split(RegExp(r'\n(?=      - name: )'))
      .skip(1)
      .map((s) => (name: RegExp(r'- name: (.*)').firstMatch(s)!.group(1)!, text: s))
      .toList();

  test('the logs step reads with the logs token, and only that token', () {
    expect(steps.length, greaterThanOrEqualTo(5), reason: 'the steps were found');
    final logs = steps.where((s) => s.text.contains('supabase/scripts/logs-check.ts')).toList();
    expect(logs, hasLength(1));
    final text = logs.single.text;
    expect(text, contains('SUPABASE_LOGS_TOKEN: \${{ secrets.SUPABASE_PROD_LOGS_TOKEN }}'));
    expect(text, contains('--allow-env=SUPABASE_LOGS_TOKEN,'));
    expect(RegExp(r'secrets\.').allMatches(text), hasLength(1), reason: 'one secret in the logs step');
    expect(text, isNot(contains('SUPABASE_PROD_DEPLOY_TOKEN')));
    expect(text, isNot(contains('set -x')));
    expect(text, isNot(contains('echo')));
  });

  test('no secret in a workflow-level or job-level env: each step gets its own', () {
    final preamble = workflow.substring(0, workflow.indexOf('\n      - name: '));
    expect(preamble, contains('    environment: supabase-prod'), reason: 'the job header was found');
    expect(preamble, contains('PROJECT_REF'), reason: 'the job env was found');
    expect(preamble, isNot(contains('secrets.')));
  });

  test('no other step gets the logs token', () {
    final holders = steps.where((s) => s.text.contains('SUPABASE_PROD_LOGS_TOKEN')).map((s) => s.name).toList();
    expect(holders, hasLength(1), reason: '$holders');
    expect(holders.single, "Pig-tip's logs, problems only");
    final deployers = steps.where((s) => s.text.contains('SUPABASE_PROD_DEPLOY_TOKEN'));
    expect(deployers, isNotEmpty, reason: 'the deploy steps keep the deploy token');
  });
}
