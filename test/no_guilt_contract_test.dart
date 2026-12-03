import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/no_guilt.dart';

/// The pig-tip function filters the model's words with the app's own
/// no-guilt rules, through supabase/contracts/no-guilt.json. That file has
/// to say exactly what tool/no_guilt.dart says, in the same order: English's
/// list as `patterns`, every other shipped language's under `by_language`.
void main() {
  final contract =
      jsonDecode(File('supabase/contracts/no-guilt.json').readAsStringSync())
          as Map<String, dynamic>;
  List<(String, String)> pairs(List<dynamic> list) => [
    for (final p in list)
      ((p as Map<String, dynamic>)['pattern'] as String, p['why'] as String),
  ];

  test("supabase/contracts/no-guilt.json is tool/no_guilt.dart's list", () {
    expect(pairs(contract['patterns'] as List), [
      for (final b in bannedPhrases) (b.pattern, b.why),
    ]);
  });

  test("and every other language's, in the same order", () {
    final byLanguage = contract['by_language'] as Map<String, dynamic>;
    final others = {
      for (final e in bannedByLanguage.entries)
        if (e.key != 'en') e.key: e.value,
    };
    expect(byLanguage.keys.toList(), others.keys.toList());
    for (final e in others.entries) {
      expect(
        pairs(byLanguage[e.key] as List),
        [for (final b in e.value) (b.pattern, b.why)],
        reason: e.key,
      );
    }
  });
}
