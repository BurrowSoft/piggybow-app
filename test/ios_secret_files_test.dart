import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/backup.dart';
import 'package:piggybow/core/device.dart' show settingsChannel;
import 'package:piggybow/core/file_secret_store.dart';

/// On the iPhone's side: the settings channel sets a file's
/// Data Protection class and answers the class read back, with
/// FileManager's attributes (every iOS version); and the app keeps the
/// lock's and pig tips' secrets in such files, each with its own class.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');

  test('protectFile asks for the class and answers the class read back; nothing on an error', () async {
    const channel = MethodChannel(settingsChannel);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return 'complete';
    });
    expect(await protectFile('/support/secrets/lock/app_lock.hash.part', 'complete'), 'complete');
    expect(calls.single.method, protectFileMethod);
    expect(calls.single.arguments, {'path': '/support/secrets/lock/app_lock.hash.part', 'protection': 'complete'});
    messenger.setMockMethodCallHandler(channel, (call) async => throw PlatformException(code: 'not-protected'));
    expect(await protectFile('/support/secrets/lock/x.part', 'complete'), isNull);
  });

  test('AppDelegate: the class set on the file and read back with its attributes; both classes known', () {
    final swift = read('ios/Runner/AppDelegate.swift');
    expect(swift, contains('static let protectFile = "$protectFileMethod"'));
    expect(swift, contains('case AppDelegate.protectFile:'));
    expect(swift, contains('setAttributes([.protectionKey: wanted], ofItemAtPath: path)'));
    expect(swift, contains('attributesOfItem(atPath: path)[.protectionKey]'));
    for (final p in FileProtection.values) {
      expect(swift, contains('"${p.name}": .${p.name}'), reason: p.name);
    }
  });

  test('main: on an iPhone the lock and pig tips keep their secrets in files, each with its class', () {
    final main = read('lib/main.dart');
    expect(main, contains("store: secretFiles('lock', FileProtection.complete)"));
    expect(main, contains("store: secretFiles('tips', FileProtection.completeUntilFirstUserAuthentication)"));
    expect(main, isNot(contains('store: const KeystoreSecretStore()')), reason: 'the store follows the platform');
  });
}
