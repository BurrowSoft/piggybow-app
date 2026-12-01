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

  test('iOS: the folder is marked out of the backup through its channel; no photo-library permission', () {
    final delegate = read('ios/Runner/AppDelegate.swift');
    expect(delegate, contains('name: "${ReceiptPhotos.channel}"'));
    expect(delegate, contains('call.method == "${ReceiptPhotos.excludeMethod}"'));
    expect(delegate, contains('values.isExcludedFromBackup = true'));
    expect(delegate, contains('try url.setResourceValues(values)'));
    final plist = read('ios/Runner/Info.plist');
    expect(plist, isNot(contains('NSPhotoLibrary')));
  });
}
