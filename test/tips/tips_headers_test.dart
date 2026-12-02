import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The pig-tip function's x-tip-* headers are for the staging run: the app
/// reads only x-tip-model, the model named with a tip (kept for a report).
/// The rest (x-tip-why, x-tip-why-detail, x-tip-usage, x-tip-region) it
/// never reads, so nothing the server says about a held tip reaches the app.
void main() {
  test('of the x-tip headers, the app reads only x-tip-model', () {
    final read = <String>{};
    final sources = Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));
    for (final file in sources) {
      read.addAll(RegExp('x-tip-[a-z-]*').allMatches(file.readAsStringSync().toLowerCase()).map((m) => m[0]!));
    }
    expect(read, {'x-tip-model'});
  });
}
