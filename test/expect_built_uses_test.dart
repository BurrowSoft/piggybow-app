import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// F-EXPECT-REACHABLE: expectBuilt is the way out of expectScreen's
/// reachable check, for a screen meant to be behind a sheet or the lock.
/// Each use is listed here, so none can quietly replace an expectScreen that
/// went red: a new one fails this test until it's added, with its reason.
void main() {
  const allowed = {
    // Home stays built under the modal Add sheet, which holds the screen
    // reader.
    "test/add_shortcut_test.dart: tester.expectBuilt('home-screen', behind: 'the Add sheet');",
  };

  test('every expectBuilt call is one of the listed ones', () {
    final found = <String>{};
    final files = Directory('test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => !f.path.endsWith('expect_built_uses_test.dart'))
        .where((f) => !f.path.endsWith('helpers.dart'));
    for (final f in files) {
      for (final line in f.readAsLinesSync()) {
        if (line.contains('expectBuilt(')) {
          found.add('${f.path.replaceAll(r'\', '/')}: ${line.trim()}');
        }
      }
    }
    // Presence first: the one known use is found, so the scan works.
    expect(found, isNotEmpty, reason: 'the scan found the known use');
    expect(found, allowed);
  });
}
