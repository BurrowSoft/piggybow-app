import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/device.dart';

/// The Home Screen quick action on iPhone (a long press on the app's icon):
/// "Add a spend", as Android's launcher shortcut, handed to Flutter through
/// LaunchAction as Siri's is (voice_add_test.dart). Flutter's side, the
/// shortcut's addSpend with no amount, is add_shortcut_test.dart's and
/// voice_add_test.dart's. There's no Mac here: these read the files, and
/// ios-compile builds them.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');
  final plist = read('ios/Runner/Info.plist');
  final scene = read('ios/Runner/SceneDelegate.swift');
  final intent = read('ios/Runner/AddSpendIntent.swift');
  const type = 'com.burrowsoft.piggybow.addSpend';
  const languages = ['en', 'de', 'es', 'fr', 'pt'];

  /// One overriding method of SceneDelegate.swift, the one with [marker].
  String method(String marker) {
    final at = scene.indexOf(marker);
    expect(at, greaterThan(0), reason: marker);
    final start = scene.lastIndexOf('override func', at);
    return scene.substring(start, scene.indexOf('\n  }\n', at) + 4);
  }

  test('Info.plist: one quick action, "Add a spend" with its symbol; no URL '
      'types and no deep links', () {
    final lists = RegExp(
      r'<key>UIApplicationShortcutItems</key>\s*<array>([\s\S]*?)</array>',
    ).allMatches(plist).toList();
    expect(lists, hasLength(1));
    final items = RegExp(r'<dict>([\s\S]*?)</dict>')
        .allMatches(lists.single[1]!)
        .map((m) => m[1]!)
        .toList();
    expect(items, hasLength(1));
    final item = items.single;
    String value(String key) => RegExp(
      '<key>$key</key>\\s*<string>([^<]*)</string>',
    ).firstMatch(item)![1]!;
    // These keys only: no user info to carry anything else.
    expect(
      RegExp(r'<key>(\w+)</key>').allMatches(item).map((m) => m[1]).toList(),
      [
        'UIApplicationShortcutItemType',
        'UIApplicationShortcutItemTitle',
        'UIApplicationShortcutItemIconSymbolName',
      ],
    );
    expect(value('UIApplicationShortcutItemType'), type);
    expect(value('UIApplicationShortcutItemTitle'), 'Add a spend');
    expect(value('UIApplicationShortcutItemIconSymbolName'), 'plus.circle');
    expect(plist, isNot(contains('CFBundleURLTypes')));
    expect(plist, isNot(contains('FlutterDeepLinkingEnabled')));
  });

  test('its title in each language: Siri\'s "Add a spend", word for word', () {
    final line = RegExp(r'^"Add a spend" = "([^"]+)";$', multiLine: true);
    for (final language in languages) {
      final siri = line
          .firstMatch(read('ios/Runner/$language.lproj/Localizable.strings'))![1]!;
      final strings = read('ios/Runner/$language.lproj/InfoPlist.strings');
      final titles = line.allMatches(strings).map((m) => m[1]).toList();
      expect(titles, [siri], reason: language);
      expect(strings, isNot(contains('\u00a0')), reason: language);
    }
    expect(
      line.firstMatch(read('ios/Runner/en.lproj/InfoPlist.strings'))![1],
      'Add a spend',
    );
  });

  test("Swift's names: Info.plist's type, and Dart's addSpend", () {
    expect(intent, contains('static let addSpendShortcutType = "$type"'));
    expect(intent, contains('static let addSpend = "$addSpendAction"'));
  });

  test("a cold start: asked first, with no amount, then Flutter's own start", () {
    final cold = method('willConnectTo session: UISceneSession');
    expect(
      cold,
      contains(
        'if connectionOptions.shortcutItem?.type == '
        'LaunchAction.addSpendShortcutType {\n'
        '      LaunchAction.ask(LaunchAction.addSpend, amount: nil)\n'
        '    }\n',
      ),
    );
    final ask = cold.indexOf('LaunchAction.ask(');
    final start = cold.indexOf(
      'super.scene(scene, willConnectTo: session, options: connectionOptions)',
    );
    expect(ask, greaterThan(0));
    expect(start, greaterThan(ask));
    expect(RegExp(r'super\.').allMatches(cold), hasLength(1));
  });

  test('the app running: ours answered once, with true, and not passed on; '
      "any other item goes to Flutter's delegate", () {
    final warm = method('performActionFor shortcutItem: UIApplicationShortcutItem');
    const guard = 'guard shortcutItem.type == LaunchAction.addSpendShortcutType else {\n';
    final at = warm.indexOf(guard);
    expect(at, greaterThan(0));
    final end = warm.indexOf('      return\n    }\n', at);
    expect(end, greaterThan(at));
    final others = warm.substring(at, end);
    expect(
      others,
      contains(
        'super.windowScene(\n'
        '        windowScene, performActionFor: shortcutItem, '
        'completionHandler: completionHandler)\n',
      ),
    );
    final ours = warm.substring(end);
    expect(ours, isNot(contains('super.')));
    final ask = ours.indexOf('LaunchAction.ask(LaunchAction.addSpend, amount: nil)\n');
    expect(ask, greaterThan(0));
    expect(RegExp(r'completionHandler\(').allMatches(ours), hasLength(1));
    expect(ours.indexOf('completionHandler(true)'), greaterThan(ask));
  });

  test('never an amount, and nothing else, from the quick action', () {
    expect(RegExp(r'LaunchAction\.ask\(').allMatches(scene), hasLength(2));
    expect(
      RegExp(r'LaunchAction\.ask\(LaunchAction\.addSpend, amount: nil\)')
          .allMatches(scene),
      hasLength(2),
    );
    for (final never in ['userInfo', 'localizedSubtitle', 'URLSession', 'Double']) {
      expect(scene, isNot(contains(never)), reason: never);
    }
  });
}
