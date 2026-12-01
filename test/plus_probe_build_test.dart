import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';

/// AppConfig.plusProbeBuild: the Plus probe's build is PLUS_TEST_TRACK and a
/// build name ending in -plusprobe together, never either alone
/// (plus_probe_guard_test pins where it's read, and the Android build's
/// matching stop).
void main() {
  test('only PLUS_TEST_TRACK and -plusprobe together', () {
    expect(AppConfig.plusProbeBuild(testTrack: true, buildName: '0.2.0-plusprobe'), isTrue);
    for (final (testTrack, name) in [
      (false, '0.2.0-plusprobe'),
      (true, '0.2.0'),
      (true, ''),
      (true, '0.2.0-plusprobe1'),
      (true, '0.2.0-PLUSPROBE'),
      (true, '0.2.0-plusprobe '),
      (false, '0.2.0'),
      (false, ''),
    ]) {
      expect(
        AppConfig.plusProbeBuild(testTrack: testTrack, buildName: name),
        isFalse,
        reason: 'testTrack $testTrack, "$name"',
      );
    }
    expect(AppConfig.plusProbeSuffix, '-plusprobe');
  });

}
