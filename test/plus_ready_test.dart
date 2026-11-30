import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/policy.dart';

/// Plus in a release build: only once it's ready (AppConfig.plusReady), and
/// the paywall's Start only with both legal links (plusLinksReady).
///
/// The group "set before the flip" fails until the Plus-on texts exist:
/// the Terms of Use's version and the live terms page in every env file.
/// It's the flip's own checklist, so it can't land half-done.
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

  group('set before the flip (fails until the Plus-on texts exist)', () {
    test("the Terms of Use's version is the terms page's effective date", () {
      expect(PolicyVersions.terms, matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
    });

    for (final flavor in ['dev', 'staging', 'prod']) {
      test('$flavor: TERMS_URL is the live terms page on piggybow.com', () {
        final env = jsonDecode(File('env/$flavor.json').readAsStringSync()) as Map<String, dynamic>;
        final url = Uri.tryParse(env['TERMS_URL'] as String? ?? '');
        expect(url?.scheme, 'https');
        expect(url?.host, anyOf('piggybow.com', 'www.piggybow.com'));
        expect(url?.path, isNotEmpty);
      });
    }
  });
}
