import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// The admin-suggestions contract is shared with BurrowSoft's admin page:
/// the same file for every app. It's kept byte for byte, so any edit here
/// is deliberate and goes back to its owners first.
void main() {
  const path = 'supabase/contracts/admin-suggestions.json';

  test('the shared admin contract is byte for byte the agreed version', () {
    final bytes = File(path).readAsBytesSync();
    expect(bytes, hasLength(18866));
    expect(
      sha256.convert(bytes).toString(),
      '4859859005a94ff03b287238c0a706b681e999f5d9725409dcbc1d5cf1fe1506',
    );
  });

  test('it is the admin-suggestions contract, and valid JSON', () {
    final contract =
        jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
    expect(contract['contract'], 'admin-suggestions');
  });

  test('git keeps its bytes: no line-ending normalisation', () {
    final attributes = File('.gitattributes').readAsStringSync();
    expect(attributes, contains('$path -text'));
  });
}
