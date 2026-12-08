import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/core/device.dart';
import 'package:piggybow/core/launch_actions.dart';
import 'package:piggybow/features/add/entry_sheet.dart';
import 'package:piggybow/journal/entry.dart';

import 'app_lock_test.dart' show FakeBiometrics;
import 'helpers.dart';

/// The home-screen shortcut, "Add a spend" (Android): the app opens on Home
/// with the Add sheet on Spent, once per use; with the lock on, the lock
/// screen comes first. And the Android side: each flavour's shortcut opens its
/// own app, with the action and the names PiggybowActivity and Flutter share.
void main() {
  EntryType sheetStart(WidgetTester tester) => tester.widget<EntrySheet>(find.byType(EntrySheet)).start;

  group('the shortcut, used', () {
    testWidgets('from another tab: Home, with the Add sheet on Spent', (tester) async {
      final app = TestApp();
      await app.pump(tester);
      await tester.tapId('tab-me');
      tester.expectScreen('me-screen');
      app.launchActions.use();
      await tester.pumpAndSettle();
      expect(find.byType(EntrySheet), findsOneWidget);
      expect(sheetStart(tester), EntryType.spent);
      tester.expectBuilt('home-screen', behind: 'the Add sheet');
    });

    testWidgets('to start the app: the sheet once the tabs are up', (tester) async {
      final app = TestApp();
      app.launchActions.use();
      await app.pump(tester);
      await tester.pumpAndSettle();
      expect(find.byType(EntrySheet), findsOneWidget);
      expect(sheetStart(tester), EntryType.spent);
    });

    testWidgets('once per use, and none over a sheet already up', (tester) async {
      final app = TestApp();
      await app.pump(tester);
      app.launchActions.use();
      await tester.pumpAndSettle();
      app.launchActions.use();
      await tester.pumpAndSettle();
      expect(find.byType(EntrySheet), findsOneWidget);
      expect(app.launchActions.addSpendPending.value, isFalse, reason: 'answered');
    });

    testWidgets('with the lock on: the lock screen first, then the sheet', (tester) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
      addTearDown(tester.view.reset);
      final lock = AppLock(
        store: MemorySecretStore(),
        biometrics: FakeBiometrics()..has = false,
        firstRun: MemoryFirstRunMarker(),
        iterations: 50,
      );
      await tester.runAsync(() => lock.setPin('2468'));
      lock.lockNow();
      final app = TestApp(appLock: lock);
      app.launchActions.use();
      await app.pump(tester);
      for (var i = 0; i < 100 && byId('lock-screen').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      tester.expectScreen('lock-screen');

      for (final digit in '2468'.split('')) {
        await tester.tap(byId('pin-key-$digit'));
        await tester.pump();
      }
      await tester.tap(byId('pin-key-ok'));
      await tester.pumpAndSettle();

      expect(byId('lock-screen'), findsNothing);
      expect(find.byType(EntrySheet), findsOneWidget);
      expect(sheetStart(tester), EntryType.spent);
    });
  });

  group('Android: the static shortcut', () {
    final kotlin = File('android/app/src/main/kotlin/com/burrowsoft/piggybow/PiggybowActivity.kt').readAsStringSync();

    test('PiggybowActivity and Flutter use the same names', () {
      expect(kotlin, contains('TAKE_LAUNCH_ACTION = "$takeLaunchActionMethod"'));
      expect(kotlin, contains('LAUNCH_ACTION = "$launchActionMethod"'));
      expect(kotlin, contains('ADD_SPEND = "$addSpendAction"'));
      expect(kotlin, contains('WIDGET_ADD_SPEND = "$widgetAddSpendAction"'));
      expect(kotlin, contains('WIDGET_OPEN = "$widgetOpenAction"'));
    });

    test("each flavour's shortcut opens its own app's first stop, with PiggybowActivity's action", () {
      final action = RegExp(r'ACTION_ADD_SPEND = "([^"]+)"').firstMatch(kotlin)![1]!;
      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(gradle, contains('applicationId = "com.burrowsoft.piggybow"'));
      expect(gradle, contains('applicationIdSuffix = ".dev"'));
      expect(gradle, contains('applicationIdSuffix = ".staging"'));
      const packages = {
        'main': 'com.burrowsoft.piggybow',
        'dev': 'com.burrowsoft.piggybow.dev',
        'staging': 'com.burrowsoft.piggybow.staging',
      };
      packages.forEach((set, package) {
        final xml = File('android/app/src/$set/res/xml/shortcuts.xml').readAsStringSync();
        expect(xml, contains('android:targetPackage="$package"'), reason: set);
        expect(xml, contains('android:targetClass="com.burrowsoft.piggybow.AddSpendShortcutActivity"'), reason: set);
        // Never the activity itself, nor the happy pig's launcher alias (.MainActivity): only the first stop.
        expect(xml, isNot(contains('com.burrowsoft.piggybow.PiggybowActivity')), reason: set);
        expect(xml, isNot(contains('com.burrowsoft.piggybow.MainActivity')), reason: set);
        expect(xml, contains('android:action="$action"'), reason: set);
        expect(xml, contains('android:icon="@drawable/ic_shortcut_add"'), reason: set);
        expect(xml, contains('android:shortcutShortLabel="@string/shortcut_add_short"'), reason: set);
        expect(xml, contains('android:shortcutLongLabel="@string/shortcut_add_long"'), reason: set);
      });
      expect(Directory('android/app/src/prod').existsSync(), isFalse, reason: "prod uses main's copy");
    });

    // Android starts a static shortcut with NEW_TASK and CLEAR_TASK. Aimed at
    // PiggybowActivity, that finished a running app and its open sheet; the
    // first stop clears only its own task.
    test('the first stop: no window, a task of its own, never in Recents, '
        'not exported, no intent filter', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      final at = manifest.indexOf('android:name=".AddSpendShortcutActivity"');
      expect(at, greaterThan(0), reason: 'declared');
      final activity = manifest.substring(
        manifest.lastIndexOf('<activity', at),
        manifest.indexOf('/>', at) + 2,
      );
      for (final attribute in [
        'android:exported="false"',
        'android:taskAffinity=""',
        'android:excludeFromRecents="true"',
        'android:noHistory="true"',
        'android:theme="@android:style/Theme.NoDisplay"',
      ]) {
        expect(activity, contains(attribute), reason: attribute);
      }
      // Self-closing: no intent filter, no meta-data.
      expect(activity, endsWith('/>'));
      expect(activity, isNot(contains('<intent-filter')));
    });

    test('the first stop passes on only "Add a spend", with NEW_TASK alone, '
        'and nothing from the intent it was started with', () {
      final stop = File(
        'android/app/src/main/kotlin/com/burrowsoft/piggybow/AddSpendShortcutActivity.kt',
      ).readAsStringSync();
      final code = stop.substring(stop.indexOf('class AddSpendShortcutActivity'));
      expect(
        code,
        contains(
          'startActivity(\n'
          '            Intent(this, PiggybowActivity::class.java)\n'
          '                .setAction(PiggybowActivity.ACTION_ADD_SPEND)\n'
          '                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),\n'
          '        )\n',
        ),
      );
      expect(code.indexOf('finish()'), greaterThan(code.indexOf('startActivity(')));
      expect(RegExp(r'startActivity\(').allMatches(code), hasLength(1));
      expect(RegExp(r'\.addFlags\(|\.setFlags\(|\.flags').allMatches(code), hasLength(1));
      for (final never in [
        'CLEAR_TASK',
        'intent',
        'Extra',
        'extras',
        'putExtra',
        'getData',
        'setData',
        'EXTRA_FROM_WIDGET',
      ]) {
        expect(code, isNot(contains(never)), reason: never);
      }
    });

    test('the launcher activity lists them, and they say "Add a spend"', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('<meta-data android:name="android.app.shortcuts" android:resource="@xml/shortcuts"/>'));
      final strings = File('android/app/src/main/res/values/strings.xml').readAsStringSync();
      expect(strings, contains('<string name="shortcut_add_long">Add a spend</string>'));
      expect(strings, contains('<string name="shortcut_add_short">Add</string>'));
      for (final icon in [
        'drawable/ic_shortcut_add.xml',
        'drawable-v26/ic_shortcut_add.xml',
        'drawable/ic_shortcut_add_foreground.xml',
      ]) {
        expect(File('android/app/src/main/res/$icon').existsSync(), isTrue, reason: icon);
      }
    });
  });

  // Wiring item 15 (#72 with #58): the widget's taps arrive as launch
  // actions, and from the widget the lock is asked for first.
  group('from the widget', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel(settingsChannel);

    /// What one start with [action] does: the locks asked for, and whether
    /// an Add a spend waits.
    Future<(int, bool)> take(String? action) async {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == takeLaunchActionMethod ? action : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      var locks = 0;
      final launch = PlatformLaunchActions(onFromWidget: () => locks++);
      await launch.listen();
      return (locks, launch.addSpendPending.value);
    }

    test("the widget's +: the lock first, then Add a spend", () async {
      expect(await take(widgetAddSpendAction), (1, true));
    });

    test('the widget itself: the lock first, and nothing to add', () async {
      expect(await take(widgetOpenAction), (1, false));
    });

    test('the shortcut, or no action: the lock as it is', () async {
      expect(await take(addSpendAction), (0, true));
      expect(await take(null), (0, false));
    });
  });

  // The daily reminder's "Add a spend" (reminder_scheduler.dart) asks here,
  // so the shell answers it as it answers the shortcut.
  test('the reminder\'s "Add a spend": the same pending Add, answered once', () {
    final launch = PlatformLaunchActions();
    launch.askAddSpend();
    expect(launch.addSpendPending.value, isTrue);
    expect(launch.takeAddSpend(), isTrue);
    expect(launch.takeAddSpend(), isFalse);
  });
}
