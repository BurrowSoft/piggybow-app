import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/features/app_icon/app_icon.dart';

/// Feature 44's platform side: Android's launcher aliases (one per icon, the
/// happy pig's still named .MainActivity so an update moves no one's
/// home-screen icon), the switch in PiggybowActivity.kt, iOS's alternate
/// icons, and the icons themselves, made by tool/icons/generate.mjs.
void main() {
  String read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');
  const kotlin = 'android/app/src/main/kotlin/com/burrowsoft/piggybow/PiggybowActivity.kt';
  const manifest = 'android/app/src/main/AndroidManifest.xml';
  final aliasOf = {
    AppIcon.happy: '.MainActivity',
    AppIcon.calm: '.IconCalm',
    AppIcon.delighted: '.IconDelighted',
    AppIcon.sleepy: '.IconSleepy',
  };
  String mipmapOf(AppIcon icon) => icon == AppIcon.happy ? 'ic_launcher' : 'ic_launcher_${icon.name}';

  /// The `<activity-alias>` named [name] in the manifest, or null.
  String? alias(String xml, String name) =>
      RegExp('<activity-alias\\s+android:name="${RegExp.escape(name)}"[\\s\\S]*?</activity-alias>').firstMatch(xml)?[0];

  group('Android', () {
    test('the activity is never a launcher entry; four aliases are, the happy one on', () {
      final xml = read(manifest);
      final activity = RegExp(r'<activity\s+android:name="\.PiggybowActivity"[\s\S]*?</activity>').firstMatch(xml)![0]!;
      expect(activity, isNot(contains('android.intent.category.LAUNCHER')));
      expect(activity, isNot(contains('android.app.shortcuts')));
      expect(RegExp('<activity-alias').allMatches(xml), hasLength(4));
      for (final icon in AppIcon.values) {
        final a = alias(xml, aliasOf[icon]!);
        expect(a, isNotNull, reason: icon.name);
        expect(a, contains('android:targetActivity=".PiggybowActivity"'), reason: icon.name);
        expect(a, contains('android:enabled="${icon == AppIcon.happy}"'), reason: icon.name);
        expect(a, contains('android:icon="@mipmap/${mipmapOf(icon)}"'), reason: icon.name);
        expect(a, contains('android:roundIcon="@mipmap/${mipmapOf(icon)}"'), reason: icon.name);
        expect(a, contains('<category android:name="android.intent.category.LAUNCHER"/>'), reason: icon.name);
        // "Add a spend" stays in the long-press menu whichever icon is on.
        expect(a, contains('<meta-data android:name="android.app.shortcuts" android:resource="@xml/shortcuts"/>'), reason: icon.name);
      }
      // The aliases follow the activity they point at.
      expect(xml.indexOf('<activity-alias'), greaterThan(xml.indexOf('android:name=".PiggybowActivity"')));
    });

    test('our own intents name the activity, never an alias (an alias is off whenever another icon is on)', () {
      // The shortcut, through its first stop, which starts the activity itself.
      for (final flavor in ['main', 'dev', 'staging']) {
        final xml = read('android/app/src/$flavor/res/xml/shortcuts.xml');
        expect(xml, contains('android:targetClass="com.burrowsoft.piggybow.AddSpendShortcutActivity"'), reason: flavor);
      }
      final stop = read('android/app/src/main/kotlin/com/burrowsoft/piggybow/AddSpendShortcutActivity.kt');
      expect(RegExp(r'Intent\(this, PiggybowActivity::class\.java\)').allMatches(stop), hasLength(1));
      final widget = read('android/app/src/main/kotlin/com/burrowsoft/piggybow/widget/PiggybowWidget.kt');
      expect(RegExp(r'Intent\(context, PiggybowActivity::class\.java\)').allMatches(widget), hasLength(2));
      for (final file in Directory('android/app/src').listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.kt')) continue;
        expect(read(file.path), isNot(contains('MainActivity::class')), reason: file.path);
      }
      expect(File('android/app/src/main/kotlin/com/burrowsoft/piggybow/MainActivity.kt').existsSync(), isFalse);
    });

    test("the reminder's notification opens the activity, never an alias: the plugin takes the system's launch "
        'intent when it posts, and only the activity answers its first question (MAIN + INFO)', () {
      // The plugin's own code, as this build resolves it.
      final config = File('.dart_tool/package_config.json');
      final packages = (jsonDecode(config.readAsStringSync()) as Map<String, Object?>)['packages']! as List<Object?>;
      final plugin = packages.cast<Map<String, Object?>>().singleWhere((p) => p['name'] == 'flutter_local_notifications');
      final rootUri = plugin['rootUri']! as String;
      final root = config.absolute.uri.resolve(rootUri.endsWith('/') ? rootUri : '$rootUri/');
      final java = read(
        root.resolve('android/src/main/java/com/dexterous/flutterlocalnotifications/FlutterLocalNotificationsPlugin.java').toFilePath(),
      );
      expect(java, contains('return packageManager.getLaunchIntentForPackage(packageName);'));
      // The tap, and a button that opens the app ("Add a spend"), both from it.
      expect(RegExp(r'Intent intent = getLaunchIntent\(context\);\s+intent\.setAction\(SELECT_NOTIFICATION\);').hasMatch(java), isTrue);
      expect(
        RegExp(r'actionIntent = getLaunchIntent\(context\);\s+actionIntent\.setAction\(SELECT_FOREGROUND_NOTIFICATION_ACTION\);')
            .hasMatch(java),
        isTrue,
      );
      // Nothing points it anywhere else.
      for (final call in ['setComponent(', 'setClassName(', 'setClass(', 'setSelector(']) {
        expect(java, isNot(contains(call)), reason: call);
      }

      // getLaunchIntentForPackage looks for MAIN + INFO first: the activity has it, and nothing else does.
      final xml = read(manifest);
      final activity = RegExp(r'<activity\s+android:name="\.PiggybowActivity"[\s\S]*?</activity>').firstMatch(xml)![0]!;
      expect(
        RegExp(
          r'<intent-filter>\s*<action android:name="android.intent.action.MAIN"/>\s*'
          r'<category android:name="android.intent.category.INFO"/>\s*</intent-filter>',
        ).allMatches(activity),
        hasLength(1),
      );
      expect(RegExp('android.intent.category.INFO').allMatches(xml), hasLength(1), reason: 'no alias has it');
      for (final flavor in ['debug', 'profile', 'release']) {
        final other = read('android/app/src/$flavor/AndroidManifest.xml');
        expect(other, contains('<manifest'), reason: flavor);
        expect(other, isNot(contains('android.intent.category.INFO')), reason: flavor);
      }
    });

    test('the switch: the same names as Dart, the new alias on before the others go off, the app kept alive', () {
      final kt = read(kotlin);
      expect(kt, contains('const val APP_ICON = "$appIconMethod"'));
      expect(kt, contains('const val SET_APP_ICON = "$setAppIconMethod"'));
      expect(kt, contains('const val DEFAULT_ICON_ALIAS = ".MainActivity"'));
      for (final icon in AppIcon.values) {
        final value = icon == AppIcon.happy ? 'DEFAULT_ICON_ALIAS' : '"${aliasOf[icon]}"';
        expect(kt, contains('"${icon.name}" to $value'), reason: icon.name);
      }
      final setIcon = RegExp(r'private fun setIcon\(alias: String\) \{[\s\S]*?\n    \}').firstMatch(kt)![0]!;
      final on = setIcon.indexOf('COMPONENT_ENABLED_STATE_ENABLED');
      final off = setIcon.indexOf('COMPONENT_ENABLED_STATE_DISABLED');
      expect(on, greaterThan(0));
      expect(off, greaterThan(on), reason: 'never a moment with no launcher entry');
      expect(RegExp('PackageManager.DONT_KILL_APP').allMatches(setIcon), hasLength(2));
      expect(kt, contains('ComponentName(this, "com.burrowsoft.piggybow\$alias")'));
    });

    test('each icon is an adaptive icon with a monochrome layer for themed icons, and legacy PNGs', () {
      const res = 'android/app/src/main/res';
      for (final icon in AppIcon.values) {
        final adaptive = read('$res/mipmap-anydpi-v26/${mipmapOf(icon)}.xml');
        final stem = icon == AppIcon.happy ? 'ic_launcher' : 'ic_launcher_${icon.name}';
        expect(adaptive, contains('<background android:drawable="@color/ic_launcher_background" />'), reason: icon.name);
        expect(adaptive, contains('<foreground android:drawable="@drawable/${stem}_foreground" />'), reason: icon.name);
        expect(adaptive, contains('<monochrome android:drawable="@drawable/${stem}_monochrome" />'), reason: icon.name);
        expect(File('$res/drawable/${stem}_foreground.xml').existsSync(), isTrue, reason: icon.name);
        expect(File('$res/drawable/${stem}_monochrome.xml').existsSync(), isTrue, reason: icon.name);
        for (final density in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
          expect(File('$res/mipmap-$density/${mipmapOf(icon)}.png').existsSync(), isTrue, reason: '${icon.name} $density');
        }
        // The picker shows the icon itself.
        expect(File('assets/app_icon/${icon.name}.svg').existsSync(), isTrue, reason: icon.name);
      }
    });
  });

  group('iOS', () {
    test('three alternate icon sets, named in every Runner configuration, and the switch under the same names', () {
      final project = read('ios/Runner.xcodeproj/project.pbxproj');
      final primary = RegExp(r'ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;').allMatches(project).length;
      expect(primary, greaterThan(0));
      expect(
        RegExp(r'ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;\n\t+ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "AppIcon-Calm AppIcon-Delighted AppIcon-Sleepy";')
            .allMatches(project),
        hasLength(primary),
      );
      final swift = read('ios/Runner/AppDelegate.swift');
      expect(swift, contains('static let appIcon = "$appIconMethod"'));
      expect(swift, contains('static let setAppIcon = "$setAppIconMethod"'));
      expect(swift, contains('UIApplication.shared.setAlternateIconName('));
      expect(swift, contains('UIApplication.shared.supportsAlternateIcons'));
      for (final icon in AppIcon.values.where((i) => i != AppIcon.happy)) {
        final set = 'AppIcon-${icon.name[0].toUpperCase()}${icon.name.substring(1)}';
        expect(swift, contains('"${icon.name}": "$set"'), reason: icon.name);
        expect(File('ios/Runner/Assets.xcassets/$set.appiconset/$set.png').existsSync(), isTrue, reason: set);
        expect(read('ios/Runner/Assets.xcassets/$set.appiconset/Contents.json'), contains('"filename": "$set.png"'), reason: set);
      }
    });
  });

  group('the generator', () {
    late Directory temp;
    setUp(() => temp = Directory.systemTemp.createTempSync('icon_generator'));
    tearDown(() => temp.deleteSync(recursive: true));

    test('re-run, every text output is the repo\'s byte for byte, and only the marks that '
        "don't read on the rainbow are left out", () {
      final src = Directory('${temp.path}/tool/icons/src')..createSync(recursive: true);
      for (final f in Directory('tool/icons/src').listSync().whereType<File>()) {
        f.copySync('${src.path}/${f.uri.pathSegments.last}');
      }
      final run = Process.runSync('node', ['tool/icons/generate.mjs', '--text-only', temp.path]);
      expect(run.exitCode, 0, reason: '${run.stderr}');
      final out = '${run.stdout}';
      // The marks left out of the icons: delighted's two upper sparkles, which
      // vanish into the orange and yellow bands; sleepy keeps its z's.
      expect(out, contains('happy: every face mark kept'));
      expect(out, contains('calm: every face mark kept'));
      expect(out, contains('delighted: left out of the icon, unreadable on the rainbow: #F3C24F on #F2A07B, #F3C24F; #F2A07B on #F2A07B, #F3C24F'));
      expect(out, contains('sleepy: every face mark kept'));
      final written = [
        for (final f in temp.listSync(recursive: true).whereType<File>())
          if (!f.path.contains('${Platform.pathSeparator}tool${Platform.pathSeparator}')) f,
      ];
      expect(written.length, greaterThan(15));
      for (final f in written) {
        final relative = f.path.substring(temp.path.length + 1).replaceAll(r'\', '/');
        expect(f.readAsBytesSync(), File(relative).readAsBytesSync(), reason: relative);
      }
    });
  });
}
