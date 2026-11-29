import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Flutter's engine artifacts (io.flutter) are fetched only from Flutter's
/// own repository. Google's and Maven Central's never get asked for them, so
/// a rate limit there (429) can't fail a build that needs an engine jar.
void main() {
  test("google() and mavenCentral() never serve Flutter's engine", () {
    final gradle = File('android/build.gradle.kts').readAsStringSync();
    for (final repo in ['google', 'mavenCentral']) {
      expect(
        RegExp(
          '$repo \\{\\s*content \\{ excludeGroup\\("io\\.flutter"\\) \\}\\s*\\}',
        ).hasMatch(gradle),
        isTrue,
        reason: repo,
      );
    }
    // And no bare google() or mavenCentral() anywhere else in the file.
    expect(gradle, isNot(contains('google()')));
    expect(gradle, isNot(contains('mavenCentral()')));
  });
}
