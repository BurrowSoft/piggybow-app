import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/journal/receipt_photos.dart';

/// Feature 43 on each system: the photo folder is never in the phone's own
/// backup (Android's rules name only the journal and the settings; iOS marks
/// the folder), and photos need no photo, media or camera permission.
void main() {
  String read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');

  test("Android: every backup rule file includes only the journal and the settings, never the photos", () {
    const res = 'android/app/src/main/res';
    final include = RegExp(r'<include\b[^>]*\bpath="([^"]*)"');
    for (final file in ['$res/xml/data_extraction_rules.xml', '$res/xml-v28/backup_rules.xml']) {
      final xml = read(file);
      expect(
        include.allMatches(xml).map((m) => m[1]).toSet(),
        {JournalStore.fileName, 'FlutterSharedPreferences.xml'},
        reason: file,
      );
      expect(xml, isNot(contains(ReceiptPhotos.folderName)), reason: file);
    }
    // Android 8 and below: nothing at all.
    expect(include.hasMatch(read('$res/xml/backup_rules.xml')), isFalse);
  });

  test('Android: no camera, photo, media or storage permission', () {
    final permissions = read('android/expected-permissions.txt');
    for (final name in ['CAMERA', 'READ_MEDIA_', 'READ_EXTERNAL_STORAGE', 'WRITE_EXTERNAL_STORAGE', 'ACCESS_MEDIA_LOCATION']) {
      expect(permissions, isNot(contains(name)), reason: name);
    }
  });

  test('iOS: the folder is marked out of the backup as the journal\'s is, a failure '
      'stops the photo; no photo-library permission', () {
    // The journal's own mark (core/backup.dart, the settings channel), and
    // false from it is an error here: no photo is written in that folder.
    final photos = read('lib/journal/receipt_photos.dart');
    expect(photos, contains("import '../core/backup.dart' show excludeFromBackup;"));
    expect(photos, contains('_exclude = exclude ?? markOutOfBackup'));
    expect(photos, contains('if (!await excludeFromBackup(path)) {'));
    expect(markOutOfBackup, isA<Future<void> Function(String)>());
    final delegate = read('ios/Runner/AppDelegate.swift');
    expect(delegate, contains('case AppDelegate.excludeFromBackup:'));
    expect(delegate, contains('values.isExcludedFromBackup = true'));
    expect(delegate, contains('try url.setResourceValues(values)'));
    // One channel for it: no second one of the photos' own.
    expect(delegate, isNot(contains('piggybow/files')));
    final plist = read('ios/Runner/Info.plist');
    // Photos are read through the picker only, never saved to the library.
    expect(plist, contains('<key>NSPhotoLibraryUsageDescription</key>'));
    expect(plist, isNot(contains('NSPhotoLibraryAddUsageDescription')));
  });
}
