import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';

/// iOS flavors must stay in step with the Android productFlavors (same ids,
/// same names) and with codemagic.yaml. There is no Mac here, so these file
/// checks are what keeps a broken iOS project from waiting for a cloud build.
void main() {
  const flavors = ['dev', 'staging', 'prod'];
  const modes = ['Debug', 'Release', 'Profile'];

  final gradle = File('android/app/build.gradle.kts').readAsStringSync();
  final pbx = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
  final plist = File('ios/Runner/Info.plist').readAsStringSync();
  final codemagic = File('codemagic.yaml').readAsStringSync();

  String androidId(String flavor) {
    final base = RegExp(r'applicationId = "([^"]+)"')
        .firstMatch(gradle)!
        .group(1)!;
    final block = RegExp('create\\("$flavor"\\) \\{([^}]*)\\}')
        .firstMatch(gradle)!
        .group(1)!;
    final suffix = RegExp(r'applicationIdSuffix = "([^"]+)"')
        .firstMatch(block)
        ?.group(1);
    return base + (suffix ?? '');
  }

  String androidName(String flavor) {
    final block = RegExp('create\\("$flavor"\\) \\{([^}]*)\\}')
        .firstMatch(gradle)!
        .group(1)!;
    return RegExp(r'resValue\("string", "app_name", "([^"]+)"\)')
        .firstMatch(block)!
        .group(1)!;
  }

  String setting(String xcconfig, String key) =>
      RegExp('^$key = (.+)\$', multiLine: true).firstMatch(xcconfig)!.group(1)!;

  test('the flavors are exactly dev, staging and prod, on both platforms', () {
    expect(
      RegExp(r'create\("(\w+)"\) \{\s*dimension = "env"')
          .allMatches(gradle)
          .map((m) => m.group(1)),
      flavors,
    );
    final schemes = Directory('ios/Runner.xcodeproj/xcshareddata/xcschemes')
        .listSync()
        .map((f) => f.uri.pathSegments.last)
        .toList()
      ..sort();
    expect(schemes, ['Runner.xcscheme', for (final f in flavors) '$f.xcscheme']..sort());
  });

  for (final flavor in flavors) {
    test('$flavor: scheme, configurations and xcconfigs match Android', () {
      final scheme = File(
        'ios/Runner.xcodeproj/xcshareddata/xcschemes/$flavor.xcscheme',
      ).readAsStringSync();
      final used = RegExp(r'buildConfiguration = "([^"]+)"')
          .allMatches(scheme)
          .map((m) => m.group(1))
          .toSet();
      expect(used, {'Debug-$flavor', 'Release-$flavor', 'Profile-$flavor'});
      // Flutter needs the SPM pre-action in every scheme it builds.
      expect(scheme, contains('xcode_backend.sh&quot; prepare'));

      for (final mode in modes) {
        final cfg = '$mode-$flavor';
        // Project, Runner and RunnerTests each have the configuration.
        expect('name = "$cfg";'.allMatches(pbx).length, 3, reason: cfg);
        expect(
          RegExp(
            'baseConfigurationReference = [0-9A-F]{24} /\\* $cfg\\.xcconfig \\*/;',
          ).allMatches(pbx).length,
          1,
          reason: '$cfg: the Runner target uses its own xcconfig',
        );
        final xc = File('ios/Flutter/$cfg.xcconfig').readAsStringSync();
        final pods = '${mode.toLowerCase()}-$flavor';
        expect(xc, contains('Pods-Runner.$pods.xcconfig"'));
        expect(xc, contains('#include "Generated.xcconfig"'));
        expect(setting(xc, 'PRODUCT_BUNDLE_IDENTIFIER'), androidId(flavor));
        expect(setting(xc, 'APP_DISPLAY_NAME'), androidName(flavor));
        expect(setting(xc, 'DEVELOPMENT_TEAM'), 'MWHGM7ZHML');
      }
    });
  }

  test('only unflavored configs set the app bundle id in the project', () {
    // A target setting would silently override the flavor xcconfig.
    final ids = RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = ([^;]+);')
        .allMatches(pbx)
        .map((m) => m.group(1))
        .toList();
    expect(ids.where((id) => id == 'com.burrowsoft.piggybow').length, 3);
    expect(
      ids.where((id) => id != 'com.burrowsoft.piggybow'),
      everyElement('com.burrowsoft.piggybow.RunnerTests'),
    );
  });

  test('iPhone only: every config, no iPad', () {
    final families = RegExp(r'TARGETED_DEVICE_FAMILY = ([^;]+);')
        .allMatches(pbx)
        .map((m) => m.group(1))
        .toList();
    expect(families, isNotEmpty);
    expect(families, everyElement('1'));
  });

  test('the app icon and its three alternates (the app icon choice), and no '
      'capabilities: empty entitlements', () {
    // Alternate icons need no capability: the three pigs, named in every
    // configuration (app_icon_platform_test checks each one).
    expect(
      RegExp(r'ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "([^"]*)";')
          .allMatches(pbx)
          .map((m) => m[1])
          .toSet(),
      {'AppIcon-Calm AppIcon-Delighted AppIcon-Sleepy'},
    );
    expect(
      Directory('ios/Runner/Assets.xcassets')
          .listSync()
          .map((f) => f.uri.pathSegments.where((s) => s.isNotEmpty).last)
          .where((n) => n.endsWith('.appiconset'))
          .toSet(),
      {
        'AppIcon.appiconset',
        'AppIcon-Calm.appiconset',
        'AppIcon-Delighted.appiconset',
        'AppIcon-Sleepy.appiconset',
      },
    );
    final entitlements = File('ios/Runner/Runner.entitlements').readAsStringSync();
    expect(entitlements, contains('<dict/>'));
  });

  test('Info.plist: flavor display name, no non-exempt encryption', () {
    expect(
      plist,
      contains(
        '<key>CFBundleDisplayName</key>\n\t<string>\$(APP_DISPLAY_NAME)</string>',
      ),
    );
    expect(
      plist,
      contains('<key>ITSAppUsesNonExemptEncryption</key>\n\t<false/>'),
    );
  });

  test('Info.plist asks for Face ID, the camera and the photo library only (receipt '
      'photos): no microphone, speech or location', () {
    final usage = RegExp(r'<key>(NS\w+UsageDescription)</key>')
        .allMatches(plist)
        .map((m) => m.group(1))
        .toList();
    expect(usage, ['NSFaceIDUsageDescription', 'NSCameraUsageDescription', 'NSPhotoLibraryUsageDescription']);
  });

  test('reminders: the notification delegate is set (the plugin\'s iOS setup)', () {
    expect(
      File('ios/Runner/AppDelegate.swift').readAsStringSync(),
      contains('UNUserNotificationCenter.current().delegate = self'),
    );
  });

  group('the languages iOS declares', () {
    // Only what the app offers: the App Store lists these. The languages
    // the app ships (AppConfig.shippedLanguages), English first; a language
    // joins this list when it ships.
    const regions = ['en', 'de', 'es', 'fr', 'pt'];

    List<String> strings(String block) => RegExp(r'<string>([^<]+)</string>')
        .allMatches(block)
        .map((m) => m.group(1)!)
        .toList();

    test('Info.plist and the project agree; no other lproj', () {
      final declared = RegExp(
        r'<key>CFBundleLocalizations</key>\s*<array>([\s\S]*?)</array>',
      ).firstMatch(plist)!.group(1)!;
      expect(strings(declared), regions);
      final known = RegExp(r'knownRegions = \(([^)]*)\);')
          .firstMatch(pbx)!
          .group(1)!;
      expect(
        known.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty),
        ['en', 'Base', 'de', 'es', 'fr', 'pt'],
      );
      final lprojs = Directory('ios/Runner')
          .listSync()
          .map((f) => f.uri.pathSegments.where((s) => s.isNotEmpty).last)
          .where((n) => n.endsWith('.lproj'))
          .toList()
        ..sort();
      expect(lprojs, ['Base.lproj', 'de.lproj', 'en.lproj', 'es.lproj', 'fr.lproj', 'pt.lproj']);
      // The same languages as the app ships.
      expect({...regions}, {...AppConfig.shippedLanguages});
    });

    test('each has the Face ID sentence, in the app bundle', () {
      for (final r in regions) {
        final text = File(
          'ios/Runner/$r.lproj/InfoPlist.strings',
        ).readAsStringSync();
        expect(text, contains('"NSFaceIDUsageDescription" = "'), reason: r);
        expect(text, contains('Face ID'), reason: r);
        expect(pbx, contains('path = $r.lproj/InfoPlist.strings;'), reason: r);
      }
      expect(pbx, contains('InfoPlist.strings in Resources */,'));
    });

    test('iPhone: portrait only', () {
      final iphone = RegExp(
        r'<key>UISupportedInterfaceOrientations</key>\s*<array>([\s\S]*?)</array>',
      ).firstMatch(plist)!.group(1)!;
      expect(strings(iphone), ['UIInterfaceOrientationPortrait']);
    });
  });

  // The privacy manifest lists what pig tips collect, the same as the App
  // Privacy answers; a build with a Sentry DSN also lists what the scrubbed
  // crash report contains. These tie the file to the DSN in the env files
  // iOS builds from.
  group('the privacy manifest', () {
    final manifest = File('ios/Runner/PrivacyInfo.xcprivacy')
        .readAsStringSync();
    final envFiles = RegExp(r'--dart-define-from-file=(env/[\w-]+\.json)')
        .allMatches(codemagic)
        .map((m) => m.group(1)!)
        .toSet();
    bool hasDsn(String path) {
      final env =
          jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
      return '${env['SENTRY_DSN'] ?? ''}'.trim().isNotEmpty;
    }

    test('iOS builds take their DSN only from their env files', () {
      expect(envFiles, {'env/staging.json', 'env/prod.json'});
      expect(codemagic, isNot(contains('SENTRY_DSN')));
      // The two defines of their own: every iPhone build leaves the backup
      // file out at compile time (Apple's encryption only) and names the
      // phone's own cryptography for it, whatever BACKUP_FILE says, and
      // nothing else.
      expect(
        RegExp(r'--dart-define=\S+').allMatches(codemagic).map((m) => m[0]),
        [
          for (var i = 0; i < 3; i++) ...[
            '--dart-define=BACKUP_FILE=false',
            '--dart-define=BACKUP_CRYPTO=native',
          ],
        ],
      );
    });

    test('no tracking and no tracking domains; in the app bundle', () {
      expect(manifest, contains('<key>NSPrivacyTracking</key>\n\t<false/>'));
      expect(
        manifest,
        contains('<key>NSPrivacyTrackingDomains</key>\n\t<array/>'),
      );
      expect(pbx, contains('PrivacyInfo.xcprivacy in Resources */,'));
    });

    test('the app\'s own code calls no API that needs a declared reason', () {
      // Apple's required-reason APIs: user defaults, file timestamps, system
      // boot time, disk space, active keyboards. The plugins ship their own
      // manifests; the app's code uses none, so it declares none.
      const apis = [
        'UserDefaults',
        'NSUserDefaults',
        'creationDate',
        'modificationDate',
        'NSFileCreationDate',
        'NSFileModificationDate',
        'getattrlist',
        'stat(',
        'systemUptime',
        'mach_absolute_time',
        'volumeAvailableCapacity',
        'NSFileSystemFreeSize',
        'NSFileSystemSize',
        'statfs',
        'activeInputModes',
      ];
      final code = Directory('ios/Runner')
          .listSync()
          .whereType<File>()
          .where((f) => RegExp(r'\.(swift|m|h)$').hasMatch(f.path));
      expect(code, isNotEmpty);
      for (final f in code) {
        final text = f.readAsStringSync();
        for (final api in apis) {
          expect(text, isNot(contains(api)), reason: '${f.path}: $api');
        }
      }
      expect(
        manifest,
        contains('<key>NSPrivacyAccessedAPITypes</key>\n\t<array/>'),
      );
    });

    test(
      "pig tips' types, as the App Privacy answers; crash data only with a DSN",
      () {
        final entries = RegExp(
          r'<dict>\s*<key>NSPrivacyCollectedDataType</key>\s*'
          r'<string>NSPrivacyCollectedDataType(\w+)</string>([\s\S]*?)</dict>',
        ).allMatches(manifest).toList();
        // With a DSN, also crash reports and diagnostics, never linked to the
        // person. That they are exactly what the scrubbed test event contains
        // is checked on the day a DSN is set.
        final expected = {
          ..._tipsCollect,
          if (envFiles.any(hasDsn)) ...{
            'CrashData': false,
            'OtherDiagnosticData': false,
          },
        };
        expect(_collected(entries, expected), isEmpty);
      },
    );
  });

  test('no Moodbow-era leftovers: no "moodbow", only Piggybow ids', () {
    final skip = RegExp(
      r'/(Pods|ephemeral|\.symlinks|build|xcuserdata)/|'
      r'/(Generated\.xcconfig|flutter_export_environment\.sh)$',
    );
    final files = [
      File('codemagic.yaml'),
      for (final f in Directory(
        'ios',
      ).listSync(recursive: true, followLinks: false))
        if (f is File && !skip.hasMatch(f.path.replaceAll('\\', '/'))) f,
    ];
    expect(files.length, greaterThan(20), reason: 'files found');
    final id = RegExp(r'com\.burrowsoft\.[A-Za-z0-9.]+');
    final piggybow = RegExp(
      r'^com\.burrowsoft\.piggybow(\.(dev|staging))?(\.RunnerTests)?$',
    );
    for (final f in files) {
      // latin1 reads any bytes, so image files are scanned too.
      final text = latin1.decode(f.readAsBytesSync());
      expect(text.toLowerCase(), isNot(contains('moodbow')), reason: f.path);
      for (final m in id.allMatches(text)) {
        expect(m.group(0), matches(piggybow), reason: f.path);
      }
    }
  });

  test('codemagic.yaml: manual only, no review submission, right ids', () {
    expect(codemagic, isNot(contains('triggering:')));
    // Pinned, never 'latest'.
    expect('xcode: "26.6"'.allMatches(codemagic).length, 3);
    expect(codemagic, isNot(contains('xcode: latest')));
    expect(codemagic, isNot(contains(RegExp(r'submit_to_\w+: true'))));
    expect(
      RegExp(r'app_store_connect: piggybow_asc').allMatches(codemagic).length,
      2,
    );

    String workflow(String name) =>
        RegExp('\\n  $name:\\n([\\s\\S]*?)(?=\\n  [\\w-]+:\\n|\$)')
            .firstMatch(codemagic)!
            .group(1)!;
    for (final (name, flavor) in [
      ('ios-staging', 'staging'),
      ('ios-release', 'prod'),
    ]) {
      final w = workflow(name);
      expect(w, contains('bundle_identifier: ${androidId(flavor)}\n'));
      expect(w, contains('--flavor $flavor '));
      expect(w, contains('--dart-define-from-file=env/$flavor.json'));
      expect(w, contains('--dart-define=BACKUP_FILE=false'));
      // The store version is pubspec's version name, never a hard-coded one;
      // an empty one fails the build.
      expect(w, contains("BUILD_NAME=\$(sed -n 's/^version: *"));
      expect(w, contains('test -n "\$BUILD_NAME" ||'));
      expect(w, contains('--build-name="\$BUILD_NAME"'));
      expect(w, contains('max_build_duration: 60'), reason: name);
    }

    // CI's Flutter: the release its own action sets up.
    final ciFlutter = RegExp(r'^\s*version=(\S+)$', multiLine: true)
        .allMatches(
          File('.github/actions/flutter/action.yml').readAsStringSync(),
        )
        .map((m) => m.group(1))
        .toSet();
    expect(ciFlutter, hasLength(1));
    final cmFlutter = RegExp(r'flutter: (\S+)')
        .allMatches(codemagic)
        .map((m) => m.group(1))
        .toSet();
    expect(cmFlutter, ciFlutter, reason: 'one Flutter version everywhere');
  });

  // A compile check for any branch: an unsigned release build of the prod
  // flavor that signs, uploads and publishes nothing.
  test('codemagic.yaml: ios-compile signs and uploads nothing', () {
    final w = RegExp(r'\n  ios-compile:\n([\s\S]*?)(?=\n  [\w-]+:\n|$)')
        .firstMatch(codemagic)!
        .group(1)!;
    expect(
      w,
      contains('flutter build ios --release --no-codesign --flavor prod '),
    );
    expect(w, contains('--dart-define-from-file=env/prod.json'));
    expect(w, contains('--dart-define=BACKUP_FILE=false'));
    expect(w, contains('max_build_duration: 60'));
    // The size analysis, kept with the build: what's in the binary, for the
    // export-compliance check (no app-level crypto library).
    expect(w, contains('--analyze-size --code-size-directory=build/code-size'));
    expect(w, contains('\n      - build/code-size/*.json'));
    for (final signsOrUploads in [
      'ios_signing:',
      'integrations:',
      'publishing:',
      'use-profiles',
      'build ipa',
      'app_store_connect',
    ]) {
      expect(w, isNot(contains(signsOrUploads)), reason: signsOrUploads);
    }
  });
}

/// What pig tips collect, by Apple's type, and whether each is linked to the
/// person: the App Privacy answers. The random tips ID and the IP address
/// (rate limiting) and the daily tip count per ID are linked; the summary in
/// numbers, the feelings and picks, and a reported tip are not.
const _tipsCollect = {
  'UserID': true,
  'DeviceID': true,
  'OtherFinancialInfo': false,
  'OtherUsageData': false,
  'ProductInteraction': true,
  'OtherUserContent': false,
};

/// What the manifest gets wrong against [label] (each collected type and
/// whether it's linked): another type, a wrong link, tracking, or a purpose
/// other than app functionality.
List<String> _collected(List<RegExpMatch> entries, Map<String, bool> label) {
  final problems = <String>[];
  final types = [for (final e in entries) e.group(1)!]..sort();
  if ('$types' != '${label.keys.toList()..sort()}') {
    problems.add('collected types $types');
  }
  for (final e in entries) {
    final type = e.group(1)!;
    final body = e.group(2)!;
    final linked = RegExp(
      r'<key>NSPrivacyCollectedDataTypeLinked</key>\s*<(true|false)/>',
    ).firstMatch(body)?.group(1);
    if (linked != '${label[type]}') problems.add('$type linked: $linked');
    if (!RegExp(r'<key>NSPrivacyCollectedDataTypeTracking</key>\s*<false/>')
        .hasMatch(body)) {
      problems.add('$type tracking');
    }
    final purposes = [
      for (final p in RegExp(
        r'<string>(NSPrivacyCollectedDataTypePurpose\w+)</string>',
      ).allMatches(body))
        p.group(1),
    ];
    if ('$purposes' != '[NSPrivacyCollectedDataTypePurposeAppFunctionality]') {
      problems.add('$type purposes $purposes');
    }
  }
  return problems;
}
