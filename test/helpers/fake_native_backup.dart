import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/backup/backup_flow.dart' show backupChannel, pbkdf2Method;
import 'package:piggybow/backup/backup_native.dart';

/// The iPhone's backup channel (ios/Runner/BackupChannel.swift) as a test
/// stands it in, here in test/ only, never in lib (so never in a binary):
/// package:cryptography's AES-256-GCM, and a fast stand-in for the phone's
/// PBKDF2 (SHA-256 of the password's bytes, the salt and the rounds; the
/// vectors check the real one on each side). It takes what Swift takes and
/// answers as Swift answers: work files it made, written in place; one
/// "wont-open" for a key that doesn't open and a changed file;
/// "not-a-backup" for a payload shorter than its tag.
class FakeNativeBackup {
  FakeNativeBackup(this.work);

  /// Where the work files go (the phone's cache/backup-work).
  final Directory work;

  static const channel = MethodChannel(backupChannel);

  /// Every call, in order.
  final calls = <MethodCall>[];

  /// A call to this method fails with [failCode], as Swift would.
  String? failMethod;
  String failCode = 'io';

  /// After sealFile has written its file: a test's change to it.
  void Function(String boxPath)? afterSeal;

  /// A phone that makes keys (as Android's channel does) but has none of
  /// the native backup's methods: those are MissingPluginException, so only
  /// Dart's own encryption could make or open a file.
  bool keyOnly = false;

  var _files = 0;
  final _aes = AesGcm.with256bits();

  void install() => TestDefaultBinaryMessengerBinding
      .instance
      .defaultBinaryMessenger
      .setMockMethodCallHandler(channel, _handle);

  /// No phone at the other end: every call is a MissingPluginException.
  void uninstall() => TestDefaultBinaryMessengerBinding
      .instance
      .defaultBinaryMessenger
      .setMockMethodCallHandler(channel, null);

  /// What's left in the work folder.
  List<String> get left => work.existsSync()
      ? [for (final f in work.listSync()) f.path]
      : const [];

  Future<Object?> _handle(MethodCall call) async {
    calls.add(call);
    if (keyOnly) {
      if (call.method != pbkdf2Method) throw MissingPluginException();
      final a = (call.arguments as Map<Object?, Object?>).cast<String, Object?>();
      final key = await standInKey(
        a['password']! as List<int>,
        a['salt']! as List<int>,
        a['iterations']! as int,
      );
      return Uint8List.fromList(await key.extractBytes());
    }
    if (call.method == failMethod) throw PlatformException(code: failCode);
    switch (call.method) {
      case createWorkFileMethod:
        final file = File('${work.path}/work-${++_files}')
          ..createSync(recursive: true);
        return file.path;
      case sealFileMethod:
      case openFileMethod:
        final a = (call.arguments as Map<Object?, Object?>).cast<String, Object?>();
        final input = File(a['inPath']! as String);
        final output = File(a['outPath']! as String);
        // Swift takes only files in its work folder, and writes only into one
        // it made.
        for (final f in [input, output]) {
          if (!f.path.startsWith(work.path) || !f.existsSync()) {
            throw PlatformException(code: 'bounds');
          }
        }
        final key = await standInKey(
          a['password']! as Uint8List,
          a['salt']! as Uint8List,
          a['iterations']! as int,
        );
        final nonce = a['nonce']! as Uint8List;
        final aad = a['aad']! as Uint8List;
        final bytes = input.readAsBytesSync();
        if (call.method == sealFileMethod) {
          final box = await _aes.encrypt(bytes, secretKey: key, nonce: nonce, aad: aad);
          output.writeAsBytesSync([...box.cipherText, ...box.mac.bytes]);
          afterSeal?.call(output.path);
          return null;
        }
        if (bytes.length < 16) throw PlatformException(code: notABackupCode);
        try {
          output.writeAsBytesSync(
            await _aes.decrypt(
              SecretBox(
                bytes.sublist(0, bytes.length - 16),
                nonce: nonce,
                mac: Mac(bytes.sublist(bytes.length - 16)),
              ),
              secretKey: key,
              aad: aad,
            ),
          );
        } on SecretBoxAuthenticationError {
          throw PlatformException(code: wontOpenCode);
        }
        return null;
    }
    throw MissingPluginException();
  }
}

/// The fake's key: fast, from the same bytes the phone's PBKDF2 takes.
Future<SecretKey> standInKey(List<int> password, List<int> salt, int rounds) async =>
    SecretKey(
      (await Sha256().hash([...password, 0, ...salt, 0, ...utf8.encode('$rounds')])).bytes,
    );
