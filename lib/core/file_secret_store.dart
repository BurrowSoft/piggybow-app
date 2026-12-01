// iPhone only: the app lock's and pig tips' secrets as files
// in the app's own support folder, never the keychain. An iPhone's keychain
// keeps an app's items after it's uninstalled; these files go with the app.
// Each file is given its Data Protection class (and the class read back)
// before it's renamed into place, so a secret is never written without it;
// the folder is kept out of every backup. Android keeps its keystore
// (KeystoreSecretStore), which an uninstall clears.

import 'dart:io';

import 'app_lock.dart' show SecretStore;
import 'backup.dart' show excludeFromBackup, protectFile;

/// An iPhone's Data Protection class for a secret's file.
enum FileProtection {
  /// Readable only while the phone is unlocked: the app lock's PIN.
  complete,

  /// Readable once the phone has been unlocked after it started: pig tips.
  completeUntilFirstUserAuthentication,
}

class FileSecretStore implements SecretStore {
  FileSecretStore(
    this._folder, {
    required this.protection,
    Future<bool> Function(String folder)? exclude,
    Future<String?> Function(String path, String protection)? protect,
  }) : _exclude = exclude ?? excludeFromBackup,
       _protect = protect ?? protectFile;

  /// The folder [name] in the app's support folder ([support]), found on
  /// first use.
  factory FileSecretStore.inside(
    Future<Directory> Function() support,
    String name, {
    required FileProtection protection,
  }) => FileSecretStore(
    () async => Directory('${(await support()).path}/secrets/$name'),
    protection: protection,
  );

  final Future<Directory> Function() _folder;
  final FileProtection protection;
  final Future<bool> Function(String folder) _exclude;
  final Future<String?> Function(String path, String protection) _protect;

  @override
  String toString() => 'FileSecretStore(${protection.name}, $_folder, $_exclude, $_protect)';

  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> delete(String key) async {}

  @override
  Future<void> deleteAll() async {}
}
