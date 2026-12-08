import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// F-EXPECT-REACHABLE: expectBuilt is the way out of expectScreen's
/// reachable check, for a screen meant to be behind a sheet or the lock.
/// Each use is listed here, so none can quietly replace an expectScreen that
/// went red: a new one fails this test until it's added, with its reason.
void main() {
  // One entry per call, so a second identical call counts as a new one.
  const allowed = [
    // Home stays built under the modal Add sheet, which holds the screen
    // reader.
    "test/add_shortcut_test.dart: tester.expectBuilt('home-screen', behind: 'the Add sheet');",
  ];

  test('every expectBuilt call is one of the listed ones', () {
    // Only these two files may name expectBuilt without calling it from a
    // test: this list, and the helper that defines it.
    const skipped = {'test/expect_built_uses_test.dart', 'test/helpers.dart'};
    final found = <String>[];
    final files = Directory('test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final f in files) {
      final path = f.path.replaceAll(r'\', '/');
      if (skipped.contains(path)) continue;
      for (final line in f.readAsLinesSync()) {
        if (line.contains('expectBuilt(')) found.add('$path: ${line.trim()}');
      }
    }
    // Presence first: the one known use is found, so the scan works.
    expect(found, isNotEmpty, reason: 'the scan found the known use');
    expect(found..sort(), [...allowed]..sort());
  });
}
