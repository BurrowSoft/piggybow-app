import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Feature 43 on iPhone: the camera's and the photo library's prompts, in
/// the app's five languages, each saying both things the privacy policy
/// says (only for a receipt photo; the photo stays on the phone). The photo
/// picker shows no prompt, but Apple requires the photo library's key
/// because the picker plugin references that API. The five .lproj files
/// are one variant group in the Runner target's Resources, and the regions
/// are known and listed.
void main() {
  String read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');

  test('Info.plist: the usage keys are Face ID, the camera and the photo library', () {
    final plist = read('ios/Runner/Info.plist');
    final keys = RegExp(r'<key>(NS\w+UsageDescription)</key>').allMatches(plist).map((m) => m[1]).toSet();
    expect(keys, {'NSFaceIDUsageDescription', 'NSCameraUsageDescription', 'NSPhotoLibraryUsageDescription'});
    expect(
      plist,
      contains(
        '<key>NSPhotoLibraryUsageDescription</key>\n\t<string>Piggybow opens your photos only when you choose a '
        'receipt photo for an entry. The photo stays on your phone.</string>',
      ),
    );
    expect(
      plist,
      contains(
        '<key>NSCameraUsageDescription</key>\n\t<string>Piggybow uses the camera only when you take a photo of a '
        'receipt for an entry. The photo stays on your phone.</string>',
      ),
    );
    final languages = RegExp(r'<key>CFBundleLocalizations</key>\s*<array>([\s\S]*?)</array>').firstMatch(plist)![1]!;
    expect(RegExp(r'<string>(\w+)</string>').allMatches(languages).map((m) => m[1]).toList(), ['en', 'de', 'es', 'fr', 'pt']);
  });

  test('the camera prompt in each language says both claims', () {
    // Per language: the camera, only for a receipt, for an entry, and that
    // the photo stays on the phone.
    const words = {
      'en': ['camera only', 'receipt', 'entry', 'stays on your phone'],
      'de': ['Kamera nur', 'Beleg', 'Eintrag', 'bleibt auf deinem Telefon'],
      'es': ['cámara solo', 'recibo', 'registro', 'se queda en tu teléfono'],
      'fr': ['appareil photo uniquement', 'reçu', 'entrée', 'reste sur ton téléphone'],
      'pt': ['câmera só', 'recibo', 'registro', 'fica no seu celular'],
    };
    for (final MapEntry(key: lang, value: expected) in words.entries) {
      final strings = read('ios/Runner/$lang.lproj/InfoPlist.strings');
      final line = RegExp(r'^"NSCameraUsageDescription" = "(.+)";$', multiLine: true).firstMatch(strings);
      expect(line, isNotNull, reason: lang);
      for (final w in expected) {
        expect(line![1], contains(w), reason: '$lang: $w');
      }
      // Face ID's line, the camera's, the photo library's and the quick
      // action's title (ios_quick_action_test.dart), in every language:
      // nothing else.
      final keys = RegExp(r'^"([^"]+)" =', multiLine: true).allMatches(strings).map((m) => m[1]).toSet();
      expect(
        keys,
        {'NSFaceIDUsageDescription', 'NSCameraUsageDescription', 'NSPhotoLibraryUsageDescription', 'Add a spend'},
        reason: lang,
      );
    }
  });

  test('the photo library prompt in each language says both claims', () {
    // Per language: your photos, only when you choose a receipt photo, for
    // an entry, and that the photo stays on the phone. The same words as
    // the camera's line.
    const words = {
      'en': ['photos only', 'receipt', 'entry', 'stays on your phone'],
      'de': ['Fotos nur', 'Beleg', 'Eintrag', 'bleibt auf deinem Telefon'],
      'es': ['fotos solo', 'recibo', 'registro', 'se queda en tu teléfono'],
      'fr': ['photos uniquement', 'reçu', 'entrée', 'reste sur ton téléphone'],
      'pt': ['fotos só', 'recibo', 'registro', 'fica no seu celular'],
    };
    for (final MapEntry(key: lang, value: expected) in words.entries) {
      final strings = read('ios/Runner/$lang.lproj/InfoPlist.strings');
      final line = RegExp(r'^"NSPhotoLibraryUsageDescription" = "(.+)";$', multiLine: true).firstMatch(strings);
      expect(line, isNotNull, reason: lang);
      for (final w in expected) {
        expect(line![1], contains(w), reason: '$lang: $w');
      }
    }
  });

  test('project.pbxproj: the five files in the InfoPlist.strings variant group, in Resources; regions known', () {
    final pbx = read('ios/Runner.xcodeproj/project.pbxproj');
    final group = RegExp(r'/\* InfoPlist\.strings \*/ = \{\n\t\t\tisa = PBXVariantGroup;\n\t\t\tchildren = \(\n([\s\S]*?)\t\t\t\);')
        .firstMatch(pbx)![1]!;
    expect(RegExp(r'/\* (\w+) \*/').allMatches(group).map((m) => m[1]).toList(), ['en', 'de', 'es', 'fr', 'pt']);
    for (final lang in ['en', 'de', 'es', 'fr', 'pt']) {
      expect(pbx, contains('name = $lang; path = $lang.lproj/InfoPlist.strings;'), reason: lang);
    }
    // The group is in the Runner target's Resources.
    expect(pbx, contains('/* InfoPlist.strings in Resources */ = {isa = PBXBuildFile;'));
    final regions = RegExp(r'knownRegions = \(\n([\s\S]*?)\t\t\t\);').firstMatch(pbx)![1]!;
    expect(RegExp(r'(\w+),').allMatches(regions).map((m) => m[1]).toSet(), {'en', 'Base', 'de', 'es', 'fr', 'pt'});
  });
}
