// A stub of the receipt photo store, for the tests' control run only: the
// API, doing nothing. The next commit replaces it.

import 'dart:io';
import 'dart:typed_data';

class ReceiptPhotos {
  ReceiptPhotos(this.folder, {Future<void> Function(String path)? exclude});

  static Future<ReceiptPhotos> open() async => ReceiptPhotos(Directory.systemTemp);

  static const folderName = 'receipt_photos';
  static const channel = 'com.burrowsoft.piggybow/files';
  static const excludeMethod = 'excludeFromBackup';

  final Directory folder;

  static bool isId(Object? value) => value is String;

  Future<void> prepare() async {}
  Future<void> save(String id, Uint8List jpeg) async {}
  Future<Uint8List?> read(String id) async => null;
  Future<void> delete(String id) async {}
  Future<void> keepOnly(Set<String> ids) async {}
  Future<void> wipe() async {}
}
