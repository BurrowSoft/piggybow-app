import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/device.dart' show settingsChannel;
import 'package:piggybow/features/me/me_actions.dart' show deleteEverything;
import 'package:piggybow/features/widget/widget_sync.dart';
import 'package:piggybow/journal/entry.dart';

import 'helpers.dart';

/// What the widget keeps, recorded.
class _Recording implements WidgetBridge {
  int clears = 0;
  Object? fails;

  @override
  Future<void> update(String snapshotJson) async {}

  @override
  Future<void> clear() async {
    clears++;
    if (fails case final error?) throw error;
  }
}

/// F-WG-1: Delete everything takes away what the home-screen widget keeps
/// (its last snapshot: an amount, a goal's name), whatever Plus says. A
/// build without Plus never mounts the widget's sync, so a snapshot left by
/// an earlier build with Plus would otherwise outlive "erases everything".
void main() {
  Future<(TestApp, Directory)> journalWithASave(WidgetTester tester) async {
    final app = TestApp();
    await tester.runAsync(app.openJournal);
    await tester.runAsync(
      () => app.journal.addEntry(
        type: EntryType.saved,
        amountMinor: 100000,
        currency: 'THB',
        localDate: '2026-10-01',
      ),
    );
    await app.pump(tester);
    final temp = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('widget-clear'),
    ))!;
    addTearDown(() => temp.deleteSync(recursive: true));
    return (app, temp);
  }

  testWidgets('Delete everything clears the widget, in a build without Plus', (
    tester,
  ) async {
    final (app, temp) = await journalWithASave(tester);
    // A build without Plus: the widget's sync was never mounted.
    expect(app.config.plusEnabled, isFalse);
    expect((await tester.runAsync(app.journal.entries))!, hasLength(1));
    final widget = _Recording();
    final done = (await tester.runAsync(
      () => deleteEverything(
        app.services,
        app.session,
        cache: () async => temp,
        widget: widget,
      ),
    ))!;
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(widget.clears, 1);
  });

  testWidgets("by default, the app's own widget store is the one cleared", (
    tester,
  ) async {
    final (app, temp) = await journalWithASave(tester);
    expect(app.config.plusEnabled, isFalse);
    expect(app.widgetBridge.clears, 0);
    final done = (await tester.runAsync(
      () => deleteEverything(app.services, app.session, cache: () async => temp),
    ))!;
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(app.widgetBridge.clears, 1);
  });

  testWidgets('a widget that fails to clear is a step that failed: the rest '
      'is still erased, and Me says not everything was', (tester) async {
    final (app, temp) = await journalWithASave(tester);
    final widget = _Recording()..fails = PlatformException(code: 'nope');
    final done = (await tester.runAsync(
      () => deleteEverything(
        app.services,
        app.session,
        cache: () async => temp,
        widget: widget,
      ),
    ))!;
    await tester.pumpAndSettle();
    expect(widget.clears, 1);
    expect(done, isFalse);
    expect((await tester.runAsync(app.journal.entries))!, isEmpty);
  });

  group('the settings channel', () {
    const channel = MethodChannel(settingsChannel);

    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      test('asks ${ChannelWidgetBridge.clearMethod}, on ${platform.name} too', () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final messenger = TestDefaultBinaryMessengerBinding
            .instance
            .defaultBinaryMessenger;
        final calls = <MethodCall>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        await const ChannelWidgetBridge().clear();
        expect(calls.single.method, 'clearWidget');
        expect(calls.single.arguments, isNull);
      });
    }

    test('no handler (an iPhone before 39-3): nothing to clear, no error', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final messenger = TestDefaultBinaryMessengerBinding
          .instance
          .defaultBinaryMessenger;
      var asked = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        asked++;
        throw MissingPluginException();
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await const ChannelWidgetBridge().clear();
      expect(asked, 1);
    });

    test('PiggybowActivity answers it, under the same name, by deleting the '
        "widget's store", () {
      final kotlin = File(
        'android/app/src/main/kotlin/com/burrowsoft/piggybow/PiggybowActivity.kt',
      ).readAsStringSync();
      expect(
        kotlin,
        contains('CLEAR_WIDGET = "${ChannelWidgetBridge.clearMethod}"'),
      );
      final store = File(
        'android/app/src/main/kotlin/com/burrowsoft/piggybow/widget/WidgetStore.kt',
      ).readAsStringSync();
      expect(store, contains('deleteSharedPreferences(FILE)'));
    });
  });
}
