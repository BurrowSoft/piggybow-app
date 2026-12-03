import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/device.dart' show settingsChannel;
import 'package:piggybow/features/widget/widget_sync.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/l10n/platform_text.dart';
import 'package:piggybow/router.dart';

import 'helpers.dart';

/// The iPhone's widget, the app's half: the snapshot goes to the iPhone's
/// side too (the same as Android's: widget_android_test.dart), and Me → Your
/// privacy's iPhone line waits until the iPhone widget is in and what a
/// locked iPhone shows of it has been checked on an iPhone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(settingsChannel);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final en = lookupAppLocalizations(const Locale('en'));

  group('the snapshot, handed over', () {
    late List<MethodCall> calls;
    setUp(() {
      calls = [];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
    });
    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });

    test('on an iPhone and on Android, as updateWidget with the JSON; '
        'elsewhere, nothing', () async {
      for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
        calls.clear();
        debugDefaultTargetPlatformOverride = platform;
        await const ChannelWidgetBridge().update('{"version":1}');
        expect(calls, hasLength(1), reason: '$platform');
        expect(calls.single.method, 'updateWidget');
        expect(calls.single.arguments, '{"version":1}');
      }
      calls.clear();
      for (final platform in [
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.fuchsia,
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        await const ChannelWidgetBridge().update('{"version":1}');
      }
      expect(calls, isEmpty);
    });

    test("an iPhone whose side doesn't answer yet: read as no widget, never "
        'an error', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      // As AppDelegate.swift answers a method it doesn't know.
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        throw MissingPluginException();
      });
      await const ChannelWidgetBridge().update('{"version":1}');
      expect(calls.single.method, 'updateWidget');
    });
  });

  group("Me → Your privacy: the iPhone's widget line", () {
    test("an iPhone's line waits for its widget, checked; Android's is "
        "Android's", () {
      expect(
        iphoneWidgetChecked,
        isFalse,
        reason: 'turned on only with the iPhone widget in and its '
            'locked-iPhone behaviour checked on an iPhone',
      );
      expect(privacyWidgetLine(en, TargetPlatform.android), en.mePrivacyWidget);
      expect(privacyWidgetLine(en, TargetPlatform.iOS), isNull);
      expect(
        privacyWidgetLine(en, TargetPlatform.iOS, iphoneWidget: true),
        en.mePrivacyWidgetIos,
      );
    });

    test("each language's iPhone line: Android's, then what a locked iPhone "
        'shows, with the Settings path for Face ID and Touch ID', () {
      for (final language in ['en', 'de', 'es', 'fr', 'pt']) {
        final arb = jsonDecode(
          File('lib/l10n/app_$language.arb').readAsStringSync(),
        ) as Map<String, dynamic>;
        final android = arb['mePrivacyWidget'] as String;
        final iphone = arb['mePrivacyWidgetIos'] as String;
        expect(iphone, contains('iPhone'), reason: language);
        expect(iphone, contains('Face ID'), reason: language);
        expect(iphone, contains('Touch ID'), reason: language);
        // The app lock's part, word for word.
        final lock = android.substring(android.indexOf('. ') + 2);
        expect(iphone, contains(lock), reason: language);
      }
    });

    testWidgets('an iPhone with Plus shows no widget line yet', (tester) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
      addTearDown(tester.view.reset);
      final app = TestApp(
        config: const AppConfig(flavor: Flavor.staging, plusEnabled: true),
      );
      await app.pump(tester, location: MeRoutes.privacy);
      expect(byId('me-privacy-screen'), findsOneWidget);
      // The iPhone's own lines are there.
      expect(find.text(en.privacy1Ios), findsOneWidget);
      expect(find.text(en.mePrivacyWidget), findsNothing);
      expect(find.text(en.mePrivacyWidgetIos), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });
}
