import 'package:flutter/foundation.dart' show kDebugMode, kReleaseMode;
import 'package:flutter/services.dart' show appFlavor;
import 'package:flutter/widgets.dart';

import 'policy.dart';

/// Whether this build carries the backup file at all. A compile-time
/// constant: BACKUP_FILE=false (every iPhone build, codemagic.yaml) leaves
/// the backup screens, and the encryption only they reach, out of the
/// binary, not just hidden.
const bool kBackupFileBuilt = bool.fromEnvironment(
  'BACKUP_FILE',
  defaultValue: true,
);

/// Whether the backup file's cryptography is the phone's own (CryptoKit and
/// CommonCrypto, through backup_native.dart): BACKUP_CRYPTO=native, which
/// every iPhone build passes (codemagic.yaml) and no Android build does. A
/// compile-time constant, so an iPhone build leaves Dart's AES-GCM and
/// Argon2id (package:cryptography) out of the binary; Android keeps them,
/// with the phone's PBKDF2 for version 2's key.
const bool kBackupCryptoNative =
    String.fromEnvironment('BACKUP_CRYPTO') == 'native';

/// Whether this build carries Sentry: only with a SENTRY_DSN at compile
/// time. Without one, main never reaches Sentry's code, and it's left out
/// of the binary.
const bool kSentryBuilt = String.fromEnvironment('SENTRY_DSN') != '';

/// Build-time configuration, read from `--dart-define-from-file=env/<flavor>.json`.
///
/// Only public values belong here (the Sentry DSN, page links, the pig tips
/// project's URL, publishable key and region). The journal has no server:
/// pig tips' project is the only backend, and it never sees the journal.
class AppConfig {
  const AppConfig({
    required this.flavor,
    this.sentryDsn = '',
    this.disableAnimations = false,
    this.fakeNow,
    this.thaiOffered = false,
    this.itOffered = false,
    this.appLockEnabled = true,
    this.plusEnabled = false,
    this.plusFakeStore = false,
    this.plusRowsOwned = false,
    this.backupFileEnabled = true,
    this.privacyUrl = '',
    this.supportUrl = '',
    this.termsUrl = '',
    this.aiTipsEnabled = false,
    this.tipsUrl = '',
    this.tipsAnonKey = '',
    this.tipsRegion = '',
  });

  factory AppConfig.fromEnvironment() {
    final flavor = Flavor.resolve(
      nativeFlavor: appFlavor,
      envFlavor: const String.fromEnvironment('FLAVOR'),
    );
    final isProd = flavor == Flavor.prod;
    return AppConfig(
      flavor: flavor,
      sentryDsn: const String.fromEnvironment('SENTRY_DSN'),
      // Test hooks are ignored in prod builds, whatever the env file says.
      disableAnimations:
          !isProd && const bool.fromEnvironment('DISABLE_ANIMATIONS'),
      thaiOffered: const bool.fromEnvironment('THAI_OFFERED'),
      itOffered: const bool.fromEnvironment('IT_OFFERED'),
      // The app lock is in v0.1 (plan P12): on in every build unless an env
      // file says otherwise, and none does (a test checks).
      appLockEnabled: const bool.fromEnvironment(
        'APP_LOCK_ENABLED',
        defaultValue: true,
      ),
      // Plus in a release build, Android and iPhone alike, only once it's
      // ready (plusReady): the terms' version set, and both the terms' and
      // the privacy policy's pages linked. The one other case is the Plus
      // probe's closed-test build (plusProbeBuild): PLUS_TEST_TRACK together
      // with a build name ending in -plusprobe. All are compile-time
      // constants, so any other release build has no Plus whatever its env
      // file says. android/app/build.gradle.kts still refuses PLUS_ENABLED
      // in any release but the probe's, until the release PR changes it with
      // the release manifest and the store's texts.
      plusEnabled: const bool.fromEnvironment('PLUS_ENABLED') &&
          (!kReleaseMode ||
              plusReady(
                termsVersion: PolicyVersions.terms,
                termsUrl: const String.fromEnvironment('TERMS_URL'),
                privacyUrl: const String.fromEnvironment('PRIVACY_URL'),
              ) ||
              plusProbeBuild(
                testTrack: const bool.fromEnvironment('PLUS_TEST_TRACK'),
                buildName: const String.fromEnvironment('FLUTTER_BUILD_NAME'),
              )),
      // Rows only: a debug build of staging, never a release or prod build
      // (kDebugMode is a compile-time false there).
      plusFakeStore:
          kDebugMode &&
          flavor == Flavor.staging &&
          const bool.fromEnvironment('PLUS_FAKE_STORE'),
      // Rows only, and only on top of the rows' store: the same guard, so
      // never a release or prod build either.
      plusRowsOwned:
          kDebugMode &&
          flavor == Flavor.staging &&
          const bool.fromEnvironment('PLUS_FAKE_STORE') &&
          const bool.fromEnvironment('PLUS_ROWS_OWNED'),
      // In every build, the store build included: the privacy policy and
      // Help describe the backup file. Only BACKUP_FILE=false turns it off,
      // and no env file says so (backup_ui_test).
      backupFileEnabled: kBackupFileBuilt,
      privacyUrl: const String.fromEnvironment('PRIVACY_URL'),
      supportUrl: const String.fromEnvironment('SUPPORT_URL'),
      termsUrl: const String.fromEnvironment('TERMS_URL'),
      // Pig tips: only with AI_TIPS_ENABLED, and in a release build only once
      // their texts are final too (PolicyVersions.aiTextsFinal, the consent
      // sheet's versions). Both are compile-time constants, so a release
      // build has no tips before then, whatever its env file says.
      aiTipsEnabled: const bool.fromEnvironment('AI_TIPS_ENABLED') && (!kReleaseMode || PolicyVersions.aiTextsFinal),
      tipsUrl: const String.fromEnvironment('TIPS_URL'),
      tipsAnonKey: const String.fromEnvironment('TIPS_ANON_KEY'),
      tipsRegion: const String.fromEnvironment('TIPS_REGION'),
      fakeNow: isProd
          ? null
          : DateTime.tryParse(const String.fromEnvironment('FAKE_NOW')),
    );
  }

  /// The Plus probe's build, for its own closed-test track only:
  /// PLUS_TEST_TRACK and a build name (versionName) ending in -plusprobe,
  /// both at once. Neither alone ever counts.
  static bool plusProbeBuild({required bool testTrack, required String buildName}) =>
      testTrack && buildName.endsWith(plusProbeSuffix);

  /// The build name's mark for the Plus probe's build.
  static const plusProbeSuffix = '-plusprobe';

  /// Plus may be offered in a release build: the Terms of Use have their
  /// version (PolicyVersions.terms) and both legal pages are linked.
  static bool plusReady({
    required String termsVersion,
    required String termsUrl,
    required String privacyUrl,
  }) => termsVersion.isNotEmpty && termsUrl.isNotEmpty && privacyUrl.isNotEmpty;

  /// The paywall's Start needs both legal pages linked: without either, it
  /// shows "Plus isn't available right now" instead of the plans.
  bool get plusLinksReady => termsUrl.isNotEmpty && privacyUrl.isNotEmpty;

  final Flavor flavor;

  /// Empty (dev, CI, tests, and v0.1 until a Sentry project exists): Sentry
  /// stays off entirely.
  final String sentryDsn;

  /// Staging flavor: page transitions off so Maestro flows don't wait on them.
  final bool disableAnimations;

  /// Staging flavor: a fixed "now" (ISO-8601 with offset) for deterministic dates.
  final DateTime? fakeNow;

  /// The languages every build ships (decision 97), English first: German,
  /// Portuguese (Brazilian, for every pt phone), Spanish and French.
  static const shippedLanguages = ['en', 'de', 'pt', 'es', 'fr'];

  /// Draft languages: each one is off until its translation has had a
  /// native read (Thai and Italian).
  final bool thaiOffered;
  final bool itOffered;

  /// The draft languages and whether each is offered yet.
  Map<String, bool> get _drafts => {'th': thaiOffered, 'it': itOffered};

  /// The UI languages the app can show, English first: [shippedLanguages]
  /// that are bundled, then each draft language once its switch is on. A
  /// bundled language that's neither never shows.
  List<String> shippedLocaleCodes(Iterable<String> bundled) => [
    for (final code in shippedLanguages)
      if (code == 'en' || bundled.contains(code)) code,
    for (final code in bundled)
      if (!shippedLanguages.contains(code) && (_drafts[code] ?? false)) code,
  ];

  /// App lock (PIN or the phone's biometrics): the lock screen and its
  /// settings.
  final bool appLockEnabled;

  /// Piggybow Plus: its row in Me, the paywall and its features. In a
  /// release build only once plusReady (fromEnvironment above).
  final bool plusEnabled;

  /// PLUS_FAKE_STORE: a store with prices that never buys, for the
  /// tester's rows. Debug builds of staging only.
  final bool plusFakeStore;

  /// PLUS_ROWS_OWNED: that store reports an active yearly purchase, so the
  /// tester's rows see Plus on with nothing bought. Debug builds of staging
  /// only, and only with PLUS_FAKE_STORE.
  final bool plusRowsOwned;

  /// Feature 21, the backup file: Me's Back up and Restore, and O1's
  /// "Moving from another phone?". Off in every release build until the
  /// privacy policy and Help describe it; on in debug and profile builds
  /// (BACKUP_FILE=false turns it off there too).
  final bool backupFileEnabled;

  /// The website's privacy policy, support and terms of use pages, once
  /// each is live (PRIVACY_URL, SUPPORT_URL, TERMS_URL). Empty = no link
  /// anywhere in the app, so a link never opens a page that isn't there
  /// yet.
  final String privacyUrl;
  final String supportUrl;
  final String termsUrl;

  /// AI_TIPS_ENABLED: this build offers pig tips (in English, after the
  /// consent sheet). Off in prod's env file until the release that ships
  /// them.
  final bool aiTipsEnabled;

  /// The pig tips project (TIPS_URL, `https://<ref>.supabase.co`), its
  /// publishable key (TIPS_ANON_KEY: the `apikey` header, not a secret) and
  /// its region (TIPS_REGION, sent as `x-region`). Empty: no tips.
  final String tipsUrl;
  final String tipsAnonKey;
  final String tipsRegion;
}

enum Flavor {
  dev,
  staging,
  prod;

  /// Unknown or missing values fall back to dev, never to prod.
  static Flavor parse(String value) =>
      Flavor.values.firstWhere((f) => f.name == value, orElse: () => dev);

  /// The native build flavor (`--flavor`) wins. A different FLAVOR in the env
  /// file means the wrong env file was passed (e.g. `--flavor prod` with
  /// env/staging.json): fail at startup instead of shipping test hooks.
  static Flavor resolve({String? nativeFlavor, required String envFlavor}) {
    if (nativeFlavor == null) return parse(envFlavor);
    if (envFlavor.isNotEmpty && envFlavor != nativeFlavor) {
      throw StateError(
        'FLAVOR "$envFlavor" does not match --flavor "$nativeFlavor". '
        'Pass --dart-define-from-file=env/$nativeFlavor.json.',
      );
    }
    return parse(nativeFlavor);
  }
}

/// The build's configuration, for screens that show or hide by it (Me:
/// the crash-report line, the policy and help links, the app lock).
class ConfigScope extends InheritedWidget {
  const ConfigScope({super.key, required this.config, required super.child});

  final AppConfig config;

  static AppConfig of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ConfigScope>()!.config;

  @override
  bool updateShouldNotify(ConfigScope old) => old.config != config;
}
