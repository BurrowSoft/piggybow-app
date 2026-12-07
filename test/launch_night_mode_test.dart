import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/device.dart';
import 'package:piggybow/features/me/me_actions.dart' show deleteEverything;

import 'helpers.dart';

/// The launch screen when the phone's theme and Me → Appearance differ
/// (Android 12+): Appearance is told to Android as Piggybow's own night mode
/// (LaunchNightMode.kt), so the screen before Flutter's first frame and its
/// status-bar icons follow the app's choice. Android keeps that mode outside
/// the app's prefs: Delete all my data sends "system" (the phone's again),
/// and an uninstall removes it. The look before and after is a device row
/// (SB1–SB9); these pin the wiring.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(settingsChannel);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// Every call on the settings channel, answered with nothing.
  List<MethodCall> record() {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    return calls;
  }

  List<Object?> told(List<MethodCall> calls) => [
    for (final call in calls)
      if (call.method == setNightModeMethod) call.arguments,
  ];

  String read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');
  const kotlinDir = 'android/app/src/main/kotlin/com/burrowsoft/piggybow';
  final activity = read('$kotlinDir/PiggybowActivity.kt');
  final launch = read('$kotlinDir/LaunchNightMode.kt');

  group('the call', () {
    test("Android: the choice's name, as it is", () async {
      final calls = record();
      for (final name in ['light', 'dark', 'system']) {
        await tellNightMode(name);
      }
      expect(told(calls), ['light', 'dark', 'system']);
    });

    test('iPhone: nothing is sent', () async {
      final calls = record();
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await tellNightMode('dark');
      expect(calls, isEmpty);
    });

    test('no channel, or a failed call: quiet', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'nope');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tellNightMode('dark');
      messenger.setMockMethodCallHandler(channel, null);
      await tellNightMode('light');
    });
  });

  testWidgets('Me → Appearance: each choice is told as it is saved', (
    tester,
  ) async {
    final app = TestApp();
    await app.pump(tester);
    final calls = record();
    for (final mode in [ThemeMode.dark, ThemeMode.light, ThemeMode.system]) {
      await tester.runAsync(() => app.session.setThemeMode(mode));
      expect(app.prefs.appearance, mode.name);
    }
    // "System" is only ever told as "system": the phone's (AUTO).
    expect(told(calls), ['dark', 'light', 'system']);
  });

  testWidgets("Delete everything: the launch screen is the phone's again", (
    tester,
  ) async {
    final app = TestApp()..prefs.appearance = 'dark';
    await tester.runAsync(app.openJournal);
    await app.pump(tester);
    final temp = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('night-mode'),
    ))!;
    addTearDown(() => temp.deleteSync(recursive: true));
    final calls = record();
    final done = (await tester.runAsync(
      () => deleteEverything(app.services, app.session, cache: () async => temp),
    ))!;
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(app.prefs.appearance, isNull);
    expect(told(calls), ['system']);
  });

  group('PiggybowActivity and LaunchNightMode.kt', () {
    test('the same method name, answered on the settings channel, and the '
        'saved choice applied at every start', () {
      expect(activity, contains('SET_NIGHT_MODE = "$setNightModeMethod"'));
      expect(activity, contains('call.method == SET_NIGHT_MODE'));
      expect(activity, contains('setNightMode(call.arguments as? String)'));
      expect(activity, contains('setNightMode(savedAppearance())'));
    });

    test("the saved choice is read where Flutter's prefs keep it: the legacy "
        'API, its file and its "flutter." key', () {
      expect(launch, contains('FLUTTER_PREFS = "FlutterSharedPreferences"'));
      expect(launch, contains('APPEARANCE_KEY = "flutter.device.appearance"'));
      expect(read('lib/core/local_prefs.dart'), contains("_appearanceKey = 'device.appearance'"));
      // Another prefs API (or prefix) would move the value where Kotlin
      // doesn't look, and the launch screen would quietly follow the phone.
      final dart = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      for (final file in dart) {
        final text = file.readAsStringSync();
        for (final never in ['SharedPreferencesAsync', 'SharedPreferencesWithCache', 'setPrefix(']) {
          expect(text, isNot(contains(never)), reason: '${file.path}: $never');
        }
      }
    });

    test('only "light" and "dark" fix the mode; "system", none and anything '
        'else follow the phone (LaunchNightModeTest.kt runs the mapping)', () {
      expect(launch, contains('"light" -> UiModeManager.MODE_NIGHT_NO'));
      expect(launch, contains('"dark" -> UiModeManager.MODE_NIGHT_YES'));
      expect(launch, contains('else -> UiModeManager.MODE_NIGHT_AUTO'));
      // Nowhere else in the app's Kotlin: no other way to fix it.
      final kotlin = Directory(kotlinDir)
          .listSync(recursive: true)
          .whereType<File>()
          .map((f) => f.readAsStringSync())
          .join('\n');
      for (final (fixed, times) in [
        ('MODE_NIGHT_YES', 1),
        ('MODE_NIGHT_NO', 1),
        ('setApplicationNightMode(', 1),
      ]) {
        expect(fixed.allMatches(kotlin).length, times, reason: fixed);
      }
    });

    test('Android 12+ only, and set only when it changes', () {
      final at = activity.indexOf('private fun setNightMode(');
      expect(at, greaterThan(0));
      final body = activity.substring(at, activity.indexOf('\n    }\n', at));
      expect(body, contains('if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return'));
      expect(body, contains('if (!LaunchNightMode.needsSet(last, wanted)) return'));
      expect(
        body.indexOf('needsSet'),
        lessThan(body.indexOf('setApplicationNightMode(')),
      );
      expect(body, contains('store.edit().putInt(LaunchNightMode.LAST, wanted).apply()'));
    });

    test('the mode last set is never in a phone backup: a new phone sets it '
        'again from the restored choice', () {
      expect(launch, contains('FILE = "piggybow_launch"'));
      final rules = [
        read('android/app/src/main/res/xml/data_extraction_rules.xml'),
        read('android/app/src/main/res/xml-v28/backup_rules.xml'),
      ];
      final included = RegExp(r'<include domain="(\w+)" path="([^"]+)"');
      for (final xml in rules) {
        expect(xml, isNot(contains('piggybow_launch')));
        final paths = {for (final m in included.allMatches(xml)) m[2]};
        expect(paths, {'journal.db', 'FlutterSharedPreferences.xml'});
      }
    });
  });

  group("what keeps the phone's look", () {
    test('the home-screen widget: resources only, never a colour resolved '
        'in the app (which now carries its own night mode); SB9 on a phone', () {
      for (final file in Directory('$kotlinDir/widget').listSync().whereType<File>()) {
        final text = file.readAsStringSync();
        for (final never in [
          'getColor',
          'ContextCompat',
          'Color.',
          'parseColor',
          'ColorStateList',
          'uiMode',
          'UI_MODE_NIGHT',
          'Configuration',
        ]) {
          expect(text, isNot(contains(never)), reason: '${file.path}: $never');
        }
      }
    });

    test("the reminder: drawn by the phone's system UI, with a fixed accent "
        'and one icon for day and night', () {
      final scheduler = read('lib/features/reminder/reminder_scheduler.dart');
      expect(scheduler, contains("icon: 'ic_notification'"));
      expect(scheduler, contains('color: PiggybowColors.deepRose'));
      final res = Directory('android/app/src/main/res');
      final nightIcons = res
          .listSync()
          .whereType<Directory>()
          .where((d) => d.path.contains('-night'))
          .expand((d) => d.listSync())
          .where((f) => f.path.contains('ic_notification'));
      expect(nightIcons, isEmpty);
    });
  });
}
