import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Decision 144: no check passes by not looking. A widget test that says
/// something is NOT on screen first says what IS: the screen it means (its
/// id found, expectScreen) or the target hit-testable. Otherwise a test on
/// the wrong screen, or before the screen is up, passes its "findsNothing"
/// without having looked (the tester's CH-8w on #174 was such a pass).
void main() {
  // A presence check: something found, or a screen expected, or a target
  // that a tap would reach.
  final presence = RegExp(
    r'findsOneWidget|findsWidgets|findsNWidgets|findsAtLeast|findsAny|'
    r'expectScreen|expectBuilt|hitTestable\(\)',
  );

  test('every widget test checks a presence before its first absence', () {
    final blind = <String>[];
    final files = Directory('test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('_test.dart'))
        .where((f) => !f.path.endsWith('no_blind_absence_test.dart'));
    for (final f in files) {
      final s = f.readAsStringSync();
      final starts = [
        for (final m in RegExp(r'testWidgets\(').allMatches(s)) m.start,
      ];
      for (final (i, start) in starts.indexed) {
        final end = i + 1 < starts.length ? starts[i + 1] : s.length;
        final body = s.substring(start, end);
        final absent = body.indexOf('findsNothing');
        if (absent < 0) continue;
        if (!presence.hasMatch(body.substring(0, absent))) {
          final line = '\n'.allMatches(s.substring(0, start)).length + 1;
          blind.add('${f.path.replaceAll(r'\', '/')}:$line');
        }
      }
    }
    expect(blind, isEmpty, reason: 'absence checked before any presence');
  });

  test('the control: a test that only looks for absence is caught', () {
    const body = '''
testWidgets('x', (tester) async {
  expect(find.text('Gone'), findsNothing);
});''';
    final absent = body.indexOf('findsNothing');
    expect(presence.hasMatch(body.substring(0, absent)), isFalse);
    const looked = '''
testWidgets('x', (tester) async {
  tester.expectScreen('home-screen');
  expect(find.text('Gone'), findsNothing);
});''';
    final after = looked.indexOf('findsNothing');
    expect(presence.hasMatch(looked.substring(0, after)), isTrue);
  });
}
