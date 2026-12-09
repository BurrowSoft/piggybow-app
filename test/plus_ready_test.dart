import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';

/// Plus in a release build: only once it's ready (AppConfig.plusReady), and
/// the paywall's Start only with both legal links (plusLinksReady).
/// (The Terms of Use's version and the live terms page in every env file
/// are checked by the PR that sets them, right before the Plus release.)
void main() {
  group('plusReady', () {
    const version = '2026-12-01';
    const terms = 'https://example.invalid/terms';
    const privacy = 'https://example.invalid/privacy';

    test('needs the terms version and both links', () {
      expect(AppConfig.plusReady(termsVersion: version, termsUrl: terms, privacyUrl: privacy), isTrue);
      for (final (name, v, t, p) in [
        ('no version', '', terms, privacy),
        ('no terms page', version, '', privacy),
        ('no privacy page', version, terms, ''),
        ('nothing', '', '', ''),
      ]) {
        expect(AppConfig.plusReady(termsVersion: v, termsUrl: t, privacyUrl: p), isFalse, reason: name);
      }
    });

    test('plusLinksReady: both links, or no Start', () {
      expect(const AppConfig(flavor: Flavor.staging, termsUrl: terms, privacyUrl: privacy).plusLinksReady, isTrue);
      expect(const AppConfig(flavor: Flavor.staging, privacyUrl: privacy).plusLinksReady, isFalse);
      expect(const AppConfig(flavor: Flavor.staging, termsUrl: terms).plusLinksReady, isFalse);
      expect(const AppConfig(flavor: Flavor.staging).plusLinksReady, isFalse);
    });

    test('a release build reads plusReady with the terms version and both links', () {
      final source = File('lib/core/app_config.dart').readAsStringSync();
      expect(source, contains('termsVersion: PolicyVersions.terms,'));
      expect(source, contains("termsUrl: const String.fromEnvironment('TERMS_URL'),"));
      expect(source, contains("privacyUrl: const String.fromEnvironment('PRIVACY_URL'),"));
    });
  });
}
