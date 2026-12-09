import 'package:flutter/foundation.dart' show TargetPlatform;

import '../core/app_lock.dart' show BiometricKind;
import '../features/plus/plus_store.dart' show PlusSource;
import 'gen/app_localizations.dart';

// Text that differs by platform. An iPhone never shows another platform's
// names (Apple guideline 2.3.10): no Google, Android or Play, no fingerprint
// where it has Face ID or Touch ID, and its passcode, not a "screen lock".
// Each Android-only key is read here and nowhere else; each has an iPhone
// twin: its key + "Ios", or for a store's line the App Store's ("Apple" for
// "Play"). test/platform_text_test.dart scans the ARB and lib/ for both.

bool _iPhone(TargetPlatform platform) => platform == TargetPlatform.iOS;

/// Me → App lock's Face ID or Touch ID switch, and the lock screen's button:
/// an iPhone says Face ID or Touch ID, as the system does; before it has
/// answered ([kind] null), both. Everywhere else, the general words.
String lockUseLabel(
  AppLocalizations l10n,
  BiometricKind? kind,
  TargetPlatform platform,
) => switch (kind) {
  BiometricKind.faceId => l10n.lockUseFaceId,
  BiometricKind.touchId => l10n.lockUseTouchId,
  _ => _iPhone(platform) ? l10n.lockUseBiometricsIos : l10n.lockUseBiometrics,
};

/// Me → App lock's line. An iPhone with neither Face ID nor Touch ID set up
/// (or that hasn't answered yet) says the PIN only.
String lockHintLabel(
  AppLocalizations l10n,
  BiometricKind? kind,
  TargetPlatform platform,
) => switch (kind) {
  BiometricKind.faceId => l10n.meAppLockHintFaceId,
  BiometricKind.touchId => l10n.meAppLockHintTouchId,
  _ => _iPhone(platform) ? l10n.meAppLockHintIos : l10n.meAppLockHint,
};

/// Forgot PIN, with the phone's own lock: its screen lock, or the iPhone's
/// passcode.
String lockForgotBodyDevice(AppLocalizations l10n, TargetPlatform platform) =>
    _iPhone(platform) ? l10n.lockForgotBodyDeviceIos : l10n.lockForgotBodyDevice;

/// The same, inside the open app (Change PIN, Turn off app lock): it
/// confirms it's the person, and the page goes on from there.
String lockForgotBodyDeviceInApp(
  AppLocalizations l10n,
  TargetPlatform platform,
) => _iPhone(platform)
    ? l10n.lockForgotBodyDeviceInAppIos
    : l10n.lockForgotBodyDeviceInApp;

/// Erase as the only way, inside the open app: "to fix this", not "back in".
String lockForgotBodyEraseOnlyInApp(
  AppLocalizations l10n,
  TargetPlatform platform,
) => _iPhone(platform)
    ? l10n.lockForgotBodyEraseOnlyInAppIos
    : l10n.lockForgotBodyEraseOnlyInApp;

String lockForgotUseDevice(AppLocalizations l10n, TargetPlatform platform) =>
    _iPhone(platform) ? l10n.lockForgotUseDeviceIos : l10n.lockForgotUseDevice;

/// Forgot PIN, when the phone has no lock of its own: erase is the only way.
String lockForgotBodyEraseOnly(AppLocalizations l10n, TargetPlatform platform) =>
    _iPhone(platform)
    ? l10n.lockForgotBodyEraseOnlyIos
    : l10n.lockForgotBodyEraseOnly;

/// Privacy's first line: where the entries are. On an iPhone they're kept
/// out of every backup, so it names no cloud but iCloud's.
String privacyStorage(AppLocalizations l10n, TargetPlatform platform) =>
    _iPhone(platform) ? l10n.privacy1Ios : l10n.privacy1;

/// Plus: where to cancel, in the store this phone buys from ([source]: the
/// App Store on an iPhone, Google Play on Android).
String plusCancelLine(AppLocalizations l10n, PlusSource source) =>
    source == PlusSource.apple ? l10n.plusCancelApple : l10n.plusCancelPlay;

/// Delete everything while Plus is on: the subscription keeps running until
/// it's cancelled in that store.
String deleteAllPlusLine(AppLocalizations l10n, PlusSource source) =>
    source == PlusSource.apple
    ? l10n.deleteAllPlusApple
    : l10n.deleteAllPlusPlay;

/// Whether this build has the iPhone's widget (WidgetKit) in it, and what a
/// locked iPhone shows of it has been checked on an iPhone, as
/// mePrivacyWidgetIos says. What the line says must be true before it's
/// shown: until then an iPhone shows no widget line.
const iphoneWidgetChecked = false;

/// Me → Your privacy's widget line, in builds with Plus. An iPhone's also
/// says what a locked iPhone shows, once [iphoneWidget] (its widget in and
/// checked); before that, an iPhone has none (null).
String? privacyWidgetLine(
  AppLocalizations l10n,
  TargetPlatform platform, {
  bool iphoneWidget = iphoneWidgetChecked,
}) => _iPhone(platform)
    ? (iphoneWidget ? l10n.mePrivacyWidgetIos : null)
    : l10n.mePrivacyWidget;

/// The receipt photo's second way in: a gallery on Android, the photo
/// library on an iPhone (its Photos app's own word).
String entryPhotoChooseLabel(AppLocalizations l10n, TargetPlatform platform) =>
    _iPhone(platform) ? l10n.entryPhotoChooseIos : l10n.entryPhotoChoose;
