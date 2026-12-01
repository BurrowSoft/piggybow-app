import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A release build reaches the network for pig tips only, and the phone
/// enforces the rest: a release build asks for INTERNET and nothing else of
/// the network's (ACCESS_NETWORK_STATE removed), a release that would use the
/// network for more (a crash-report DSN, or Plus with Play Billing) fails to
/// build until its manifest and the store's texts change too, and the pig
/// tips client is the only code that opens a connection.
/// android/expected-permissions.txt is the release list that the Play upload
/// and CI's release manifest are diffed against.
void main() {
  final release = File('android/app/src/release/AndroidManifest.xml')
      .readAsStringSync();
  final gradle = File('android/app/build.gradle.kts').readAsStringSync();
  List<String> lines(String path) =>
      File(path).readAsLinesSync().where((l) => l.trim().isNotEmpty).toList();
  final expected = lines('android/expected-permissions.txt');
  final debugOnly = lines('android/debug-only-permissions.txt');

  test('a release build keeps INTERNET, for pig tips, and removes ACCESS_NETWORK_STATE', () {
    expect(release, contains('xmlns:tools="http://schemas.android.com/tools"'));
    expect(
      release,
      matches(
        RegExp(
          'android:name="android\\.permission\\.ACCESS_NETWORK_STATE"'
          '\\s+tools:node="remove"',
        ),
      ),
    );
    // INTERNET comes from the main manifest, untouched here.
    expect(release, isNot(contains('android.permission.INTERNET')));
  });

  test('debug and profile builds keep INTERNET, for the Flutter tool', () {
    for (final type in ['debug', 'profile']) {
      expect(
        File('android/app/src/$type/AndroidManifest.xml').readAsStringSync(),
        contains('android:name="android.permission.INTERNET"'),
        reason: type,
      );
    }
  });

  test('the release list has INTERNET and not the network state; the debug list adds that', () {
    expect(expected, contains('android.permission.INTERNET'));
    expect(
      expected,
      isNot(contains('android.permission.ACCESS_NETWORK_STATE')),
    );
    expect(debugOnly, ['android.permission.ACCESS_NETWORK_STATE']);
    expect(expected.toSet().intersection(debugOnly.toSet()), isEmpty);
  });

  test('a release build that would use the network for more than pig tips stops', () {
    expect(gradle, contains('project.findProperty("dart-defines")'));
    expect(gradle, contains('import java.util.Base64'));
    expect(gradle, contains('Base64.getDecoder()'));
    expect(gradle, contains('it.name.contains("Release")'));
    expect(gradle, contains('dartDefines["SENTRY_DSN"]'));
    expect(gradle, contains('dartDefines["PLUS_ENABLED"] == "true"'));
    expect(gradle, contains('if (release && (dsn || plus))'));
    // Pig tips are gated in the app instead: their texts (tips_hook_test).
    expect(gradle, isNot(contains('AI_TIPS_ENABLED')));
    // And no build sets either: every env file a build reads. The one
    // exception for Plus is the probe's own file, its release allowed only
    // with PLUS_TEST_TRACK and -plusprobe (plus_probe_guard_test).
    final envs = Directory('env')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList();
    expect(envs, hasLength(4));
    for (final f in envs) {
      final env = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      expect('${env['SENTRY_DSN'] ?? ''}'.trim(), isEmpty, reason: f.path);
      if (f.path.replaceAll(r'\', '/').endsWith('env/plusprobe.json')) continue;
      expect('${env['PLUS_ENABLED']}', isNot('true'), reason: f.path);
    }
  });

  test("CI diffs the release manifest's permissions against the list", () {
    final ci = File('.github/workflows/ci.yaml').readAsStringSync();
    expect(ci, contains(':app:processStagingReleaseMainManifest'));
    expect(
      ci,
      contains(
        r'diff <(sort expected-permissions.txt) "$RUNNER_TEMP/release-permissions.txt"',
      ),
    );
    final pr = File('.github/workflows/pr-apk.yaml').readAsStringSync();
    expect(pr, contains('android/debug-only-permissions.txt'));
  });

  test('only the pig tips client opens a connection', () {
    // No network package but the iPhone tips client's two, each pinned
    // exactly; the fonts are bundled assets.
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final package in [
      'dio',
      'google_fonts',
      'cached_network_image',
      'webview_flutter',
      'flutter_cache_manager',
      'connectivity_plus',
      'firebase_core',
    ]) {
      expect(
        RegExp('^\\s+$package:', multiLine: true).hasMatch(pubspec),
        isFalse,
        reason: package,
      );
    }
    // Apple's URLSession (cupertino_http), and http for its request types.
    expect(RegExp(r'^\s+http:', multiLine: true).allMatches(pubspec), hasLength(1));
    expect(RegExp(r'^  http: 1\.6\.0$', multiLine: true).hasMatch(pubspec), isTrue);
    expect(RegExp(r'^\s+cupertino_http:', multiLine: true).allMatches(pubspec), hasLength(1));
    expect(RegExp(r'^  cupertino_http: 3\.1\.1$', multiLine: true).hasMatch(pubspec), isTrue);
    expect(pubspec, contains('asset: assets/fonts/Poppins-Regular.ttf'));
    // No network call or socket in the app's own code...
    final calls = RegExp(
      r'Image\.network|NetworkImage|SvgPicture\.network|HttpClient\(|'
      r'package:http/|package:cupertino_http/|package:dio/|WebView|WebSocket|'
      r'RawSocket|SecureSocket|Socket\.connect|ServerSocket|RawDatagramSocket',
    );
    final sources = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where(
          (f) =>
              f.path.endsWith('.dart') &&
              !f.path.replaceAll('\\', '/').contains('/l10n/gen/'),
        )
        .toList();
    expect(sources, isNotEmpty);
    // ...but the pig tips clients' own files: dart:io's client on Android,
    // Apple's URLSession on iPhone, and no socket of their own.
    const ioClient = 'lib/tips/tips_http.dart';
    const appleClient = 'lib/tips/tips_http_ios.dart';
    for (final f in sources) {
      final path = f.path.replaceAll('\\', '/');
      if (path == ioClient || path == appleClient) continue;
      expect(calls.hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
    }
    final io = File(ioClient).readAsStringSync();
    expect(RegExp(r'HttpClient\(').allMatches(io), hasLength(1));
    for (final other in [
      'package:http/',
      'package:cupertino_http/',
      'package:dio/',
      'Socket',
      'WebView',
    ]) {
      expect(io, isNot(contains(other)), reason: other);
    }
    final apple = File(appleClient).readAsStringSync();
    expect(apple, contains("import 'package:cupertino_http/cupertino_http.dart';"));
    // http only for the request's types.
    expect('package:http/'.allMatches(apple), hasLength(1));
    expect(
      apple,
      contains(
        "import 'package:http/http.dart' as http show AbortableRequest, Client, ClientException;",
      ),
    );
    // A session in memory only: no cache, cookie or credential on the phone.
    expect(apple, contains('URLSessionConfiguration.ephemeralSessionConfiguration()'));
    expect(apple, contains('..cache = null'));
    expect(apple, contains('..httpShouldSetCookies = false'));
    for (final other in ['dart:io', 'HttpClient', 'package:dio/', 'Socket', 'WebView']) {
      expect(apple, isNot(contains(other)), reason: other);
    }
  });

  test('main picks the client with Platform.isIOS, so a phone builds only '
      'its own; neither is made anywhere else', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains("import 'dart:io' show Platform;"));
    expect(
      'http: Platform.isIOS ? CupertinoTipsHttp() : IoTipsHttp(),'.allMatches(main),
      hasLength(1),
    );
    final made = <String, int>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll('\\', '/');
      if (!path.endsWith('.dart')) continue;
      final source = f.readAsStringSync();
      for (final call in ['IoTipsHttp(', 'CupertinoTipsHttp(']) {
        final n = call.allMatches(source).length;
        if (n > 0) made['$path $call'] = n;
      }
    }
    // main's one choice, and each class's own constructor.
    expect(made, {
      'lib/main.dart IoTipsHttp(': 1,
      'lib/main.dart CupertinoTipsHttp(': 1,
      'lib/tips/tips_http.dart IoTipsHttp(': 1,
      'lib/tips/tips_http_ios.dart CupertinoTipsHttp(': 1,
    });
  });

  test('the signing secrets: line endings stripped, whitespace fails', () {
    final workflow = File('.github/workflows/release-aab.yaml')
        .readAsStringSync();
    expect(
      workflow,
      contains(
        r'''KEYSTORE_B64=$(printf '%s' "$KEYSTORE_B64" | tr -d '\r\n')''',
      ),
    );
    expect(workflow, contains(r'if [[ "$KEYSTORE_B64" =~ [[:space:]] ]]'));
    // Both steps that read the alias and passwords clean them first.
    const loop =
        'for v in PIGGYBOW_UPLOAD_STORE_PASSWORD PIGGYBOW_UPLOAD_KEY_ALIAS '
        'PIGGYBOW_UPLOAD_KEY_PASSWORD; do';
    expect(loop.allMatches(workflow), hasLength(2));
    expect(
      r'''val=$(printf '%s' "${!v}" | tr -d '\r\n')'''.allMatches(workflow),
      hasLength(2),
    );
    // A workflow command decodes %25, %0D and %0A: line endings are gone, and
    // a % is escaped, so the mask is the value itself.
    expect(
      r'echo "::add-mask::${val//\%/%25}"'.allMatches(workflow),
      hasLength(2),
    );
    final build = workflow.indexOf('flutter build appbundle');
    final bundletool = workflow.indexOf('build-apks --mode=universal');
    final loops = [for (final m in loop.allMatches(workflow)) m.start];
    expect(loops.first, lessThan(build));
    expect(loops.last, lessThan(bundletool));
    expect(loops.last, greaterThan(build));
    // The certificate check stays: the upload key's owner by name.
    expect(workflow, contains("grep -q 'Owner: CN=Piggybow Upload'"));
    // Piggybow's own rules in the header, no older project's.
    expect(workflow, isNot(contains('decision 162')));
    expect(workflow, isNot(contains('pilot')));
  });

  test("Sentry's start-up provider is removed from every build, as its start "
      "timings are never traced", () {
    final main = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(
      RegExp(
        r'<provider\s+android:name="io\.sentry\.android\.core\.SentryPerformanceProvider"\s+tools:node="remove"\s*/>',
      ).hasMatch(main),
      isTrue,
      reason: 'the main manifest removes it',
    );
    expect(main, contains('xmlns:tools="http://schemas.android.com/tools"'));
    final setup = File('lib/core/sentry_setup.dart').readAsStringSync();
    expect(
      setup,
      contains('..tracesSampleRate = 0'),
      reason: "tracing off: the provider's timings would be unused",
    );
  });
}
