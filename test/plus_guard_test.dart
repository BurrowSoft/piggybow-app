import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Plus runs in a release build only once it's ready (AppConfig.plusReady:
/// the terms' version and both legal links). The Dart guard covers Android
/// and the iPhone alike; the Android build's own refusal is pinned in
/// release_no_network_test.dart.
void main() {
  test('PLUS_ENABLED counts in a release build only once Plus is ready (or in '
      'the Plus probe build), and is read once', () {
    final config = File('lib/core/app_config.dart').readAsStringSync();
    expect(
      RegExp(
        r"plusEnabled: const bool\.fromEnvironment\('PLUS_ENABLED'\) &&\s*"
        r"\(!kReleaseMode \|\|\s*"
        r"plusReady\(\s*"
        r"termsVersion: PolicyVersions\.terms,\s*"
        r"termsUrl: const String\.fromEnvironment\('TERMS_URL'\),\s*"
        r"privacyUrl: const String\.fromEnvironment\('PRIVACY_URL'\),\s*"
        r"\) \|\|\s*"
        r"plusProbeBuild\(\s*"
        r"testTrack: const bool\.fromEnvironment\('PLUS_TEST_TRACK'\),\s*"
        r"buildName: const String\.fromEnvironment\('FLUTTER_BUILD_NAME'\),\s*"
        r"\)\),",
      ).hasMatch(config),
      isTrue,
    );
    final reads = <String>[
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart'))
          for (final _ in "fromEnvironment('PLUS_ENABLED'".allMatches(f.readAsStringSync()))
            f.path,
    ];
    expect(reads, hasLength(1));
    expect(reads.single, endsWith('app_config.dart'));
    // The one place that builds Plus asks the config first.
    expect(File('lib/main.dart').readAsStringSync(), contains('!config.plusEnabled'));
  });
}
