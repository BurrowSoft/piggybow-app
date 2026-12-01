// iPhone only: the app lock's and pig tips' secrets as files
// in the app's own support folder, never the keychain. An iPhone's keychain
// keeps an app's items after it's uninstalled; these files go with the app.
// Each file is given its Data Protection class (and the class read back)
// before it's renamed into place, so a secret is never written without it;
// the folder is kept out of every backup. Android keeps its keystore
// (KeystoreSecretStore), which an uninstall clears.

import 'dart:io';

import 'app_lock.dart' show SecretStore, SecretUnavailable;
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

  /// A key is a plain lowercase name (`app_lock.hash`, `pig_tips_session`):
  /// never a path, a dot alone, or a write's part.
  static final _name = RegExp(r'^[a-z][a-z0-9_.]*$');

  Future<File> _file(String key) async {
    if (!_name.hasMatch(key) || key.endsWith(_part)) {
      throw ArgumentError.value(key, 'key', 'not a secret name');
    }
    return File('${(await _folder()).path}/$key');
  }

  static const _part = '.part';

  @override
  Future<String?> read(String key) async {
    final file = await _file(key);
    if (!await file.exists()) return null;
    try {
      return await file.readAsString();
    } on FileSystemException {
      // There, but closed: a locked iPhone. Never "none".
      throw SecretUnavailable(key);
    }
  }

  /// [value] as [key]'s file: the folder out of the backup first; then an
  /// empty part, given [protection] and read back; only then the secret in
  /// it, and the part renamed into place. Anything amiss, and nothing is.
  @override
  Future<void> write(String key, String value) async {
    final file = await _file(key);
    final folder = file.parent;
    await folder.create(recursive: true);
    if (!await _exclude(folder.path)) {
      throw FileSystemException('not kept out of the backup', folder.path);
    }
    final part = File('${file.path}$_part');
    try {
      await part.writeAsString('', flush: true);
      final now = await _protect(part.path, protection.name);
      if (now != protection.name) {
        throw FileSystemException('not given ${protection.name} (has $now)', part.path);
      }
      await part.writeAsString(value, flush: true);
      await part.rename(file.path);
    } on Object {
      if (await part.exists()) await part.delete();
      rethrow;
    }
  }

  @override
  Future<void> delete(String key) async {
    final file = await _file(key);
    for (final f in [file, File('${file.path}$_part')]) {
      if (await f.exists()) await f.delete();
    }
  }

  /// Every secret in the folder, and any part a write left (Delete all my
  /// data).
  @override
  Future<void> deleteAll() async {
    final folder = await _folder();
    if (!await folder.exists()) return;
    await for (final item in folder.list(followLinks: false)) {
      await item.delete(recursive: true);
    }
  }
}
