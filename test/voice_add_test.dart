import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/core/device.dart';
import 'package:piggybow/core/launch_actions.dart';
import 'package:piggybow/features/add/entry_sheet.dart';
import 'package:piggybow/journal/entry.dart';

import 'app_lock_test.dart' show FakeBiometrics;
import 'helpers.dart';

/// "Add a spend in Piggybow" by voice (iOS, Siri): the app opens on Home with
/// the Add sheet on Spent, the amount the person said filled in, read in the
/// journal's currency as if typed; nothing is saved until Save. An amount
/// that doesn't read opens the sheet empty. And the iOS side: the intent,
/// its phrases in five languages, and the names it shares with Dart.
void main() {
  EntryType sheetStart(WidgetTester tester) => tester.widget<EntrySheet>(find.byType(EntrySheet)).start;
  String amountText(WidgetTester tester) => tester
      .widget<TextField>(find.descendant(of: byId('add-amount'), matching: find.byType(TextField)))
      .controller!
      .text;
  Future<List<Entry>> entries(WidgetTester tester, TestApp app) async => (await tester.runAsync(app.journal.entries))!;

  TestApp german() => TestApp(
    deviceLanguage: 'de',
    deviceCountry: 'DE',
    deviceLocaleName: 'de_DE',
    currency: 'EUR',
    shippedLocales: AppConfig.shippedLanguages,
  );

  group('Siri: "Add a spend in Piggybow"', () {
    testWidgets('"12,50" on a German phone: the sheet on Spent with 12,50, and nothing saved until Save', (
      tester,
    ) async {
      final app = german();
      await app.pump(tester);
      app.launchActions.useVoice('12,50');
      await tester.pumpAndSettle();
      expect(find.byType(EntrySheet), findsOneWidget);
      expect(sheetStart(tester), EntryType.spent);
      expect(amountText(tester), '12,50');
      expect(await entries(tester, app), isEmpty, reason: 'nothing saved by voice');

      await tester.tapId('add-cat-food');
      await tester.tapId('add-submit');
      final saved = await entries(tester, app);
      expect(saved, hasLength(1));
      expect((saved.single.type, saved.single.amountMinor, saved.single.currency), (EntryType.spent, 1250, 'EUR'));
    });

    testWidgets('a currency sign around it is left out: "12,50 €" and "€12.50" read as 12,50', (tester) async {
      for (final said in ['12,50 €', '€12.50']) {
        final app = german();
        await app.pump(tester);
        app.launchActions.useVoice(said);
        await tester.pumpAndSettle();
        expect(amountText(tester), '12,50', reason: said);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('nothing said, or not an amount, or too big: the sheet on Spent, empty', (tester) async {
      for (final said in <String?>[null, '', 'zwölf', '12 50', '1.200,50', '1000000000000']) {
        final app = german();
        await app.pump(tester);
        app.launchActions.useVoice(said);
        await tester.pumpAndSettle();
        expect(find.byType(EntrySheet), findsOneWidget, reason: '$said');
        expect(sheetStart(tester), EntryType.spent, reason: '$said');
        expect(amountText(tester), '', reason: '$said');
        expect(await entries(tester, app), isEmpty, reason: '$said');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('once per use: the amount is taken with it, and a later shortcut opens empty', (tester) async {
      final app = german();
      await app.pump(tester);
      app.launchActions.useVoice('12,50');
      await tester.pumpAndSettle();
      expect(amountText(tester), '12,50');
      expect(app.launchActions.takeAddSpendAmount(), isNull, reason: 'taken with the ask');
      await tester.tapId('add-back');
      await tester.pumpAndSettle();
      app.launchActions.use();
      await tester.pumpAndSettle();
      expect(amountText(tester), '', reason: "the shortcut's Add has no amount");
    });

    testWidgets('asked with the app in the background: nothing until it is back in front, then the sheet', (
      tester,
    ) async {
      final app = german();
      await app.pump(tester);
      await tester.tapId('tab-me');
      tester.expectScreen('me-screen');
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      app.launchActions.useVoice('12,50');
      await tester.pumpAndSettle();
      expect(find.byType(EntrySheet), findsNothing, reason: 'nothing opens in the background');
      tester.expectScreen('me-screen');
      expect(
        app.launchActions.addSpendPending.value,
        isTrue,
        reason: 'left waiting, so its age is checked when the app is back, not when it was asked',
      );
      for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(find.byType(EntrySheet), findsOneWidget);
      expect(sheetStart(tester), EntryType.spent);
      expect(amountText(tester), '12,50');
    });

    testWidgets('with the lock on: the lock screen first, then the sheet with the amount', (tester) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
      addTearDown(tester.view.reset);
      final lock = AppLock(
        store: MemorySecretStore(),
        biometrics: FakeBiometrics()..has = false,
        firstRun: MemoryFirstRunMarker(),
        iterations: 50,
      );
      await tester.runAsync(() => lock.setPin('2468'));
      lock.lockNow();
      final app = TestApp(appLock: lock, currency: 'EUR');
      app.launchActions.useVoice('12.50');
      await app.pump(tester);
      for (var i = 0; i < 100 && byId('lock-screen').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      // As for the shortcut (add_shortcut_test.dart): the lock screen covers
      // the app, the sheet included, until the person unlocks.
      tester.expectScreen('lock-screen');

      for (final digit in '2468'.split('')) {
        await tester.tap(byId('pin-key-$digit'));
        await tester.pump();
      }
      await tester.pinOk('2468'.length);
      await tester.pumpAndSettle();

      expect(byId('lock-screen'), findsNothing);
      expect(find.byType(EntrySheet), findsOneWidget);
      expect(amountText(tester), '12.50');
    });

    testWidgets('with the Add sheet open: that sheet stays as it was, and the amount said is dropped', (tester) async {
      // Any Add, fresh or not: the shell leaves an open sheet alone.
      final app = german();
      await app.pump(tester);
      await tester.tapId('home-add');
      await tester.enterId('add-amount', '7');
      app.launchActions.useVoice('12,50');
      await tester.pumpAndSettle();
      expect(app.launchActions.addSpendPending.value, isFalse, reason: 'taken and answered');
      expect(app.launchActions.takeAddSpendAmount(), isNull, reason: 'taken with the Add');
      expect(find.byType(EntrySheet), findsOneWidget, reason: 'no second sheet');
      expect(amountText(tester), '7', reason: 'not the 12,50 said');
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group("Siri: an Add asked over 10 minutes ago, in the app's shell", () {
    const channel = MethodChannel(settingsChannel);
    final asked = DateTime.utc(2026, 12, 9, 8);

    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

    // The real launch actions with the phone's clock [waited] on from when
    // Siri was asked. Over 10 minutes, the shell takes the Add and answers
    // nothing. With the lock on, the lock screen still comes back first for
    // such an Add (onFromWidget runs before the age is read): accepted, as
    // it errs on the safe side.
    TestApp appAfter(Duration waited) => TestApp(
      currency: 'EUR',
      realLaunchActions: PlatformLaunchActions(phoneNow: () => asked.add(waited)),
    );

    // Siri's Add on the channel, heard in the test's own zone, so whatever
    // the shell opens after the frame is there when the frames settle.
    Future<void> ask(WidgetTester tester, TestApp app) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == takeLaunchActionMethod) return voiceAddSpendAction;
        if (call.method == takeLaunchAmountMethod) return '12.50';
        if (call.method == takeLaunchAskedAtMethod) return asked.millisecondsSinceEpoch;
        return null;
      });
      final listening = app.services.launchActions.listen();
      await tester.pumpAndSettle();
      await listening;
      await tester.pumpAndSettle();
    }

    testWidgets('exactly 10 minutes on, still in time: the sheet on Spent with the amount, as ever', (tester) async {
      final app = appAfter(const Duration(minutes: 10));
      await app.pump(tester);
      tester.expectScreen('home-screen');
      await ask(tester, app);
      expect(app.services.launchActions.addSpendPending.value, isFalse, reason: 'taken and answered');
      expect(find.byType(EntrySheet), findsOneWidget);
      expect(sheetStart(tester), EntryType.spent);
      expect(amountText(tester), '12.50');
    });

    testWidgets('on Home: Home stays, with no sheet and no message', (tester) async {
      final app = appAfter(const Duration(minutes: 10, milliseconds: 1));
      await app.pump(tester);
      tester.expectScreen('home-screen');
      await ask(tester, app);
      expect(app.services.launchActions.addSpendPending.value, isFalse, reason: 'taken and answered');
      expect(find.byType(EntrySheet), findsNothing);
      tester.expectScreen('home-screen');
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group("the platform side: Siri's action reaches Flutter", () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel(settingsChannel);

    void answer(String? action, String? amount, {int? askedAt}) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == takeLaunchActionMethod) return action;
        if (call.method == takeLaunchAmountMethod) return amount;
        if (call.method == takeLaunchAskedAtMethod) return askedAt;
        return null;
      });
    }

    test("voice: an Add older than 10 minutes opens nothing, amount and all; up to it, as before", () async {
      final asked = DateTime.utc(2026, 12, 9, 8);
      for (final (waited, opens) in [
        (Duration.zero, true),
        (const Duration(minutes: 10), true),
        (const Duration(minutes: 10, milliseconds: 1), false),
        (const Duration(hours: 5), false),
      ]) {
        answer(voiceAddSpendAction, '12,50', askedAt: asked.millisecondsSinceEpoch);
        final actions = PlatformLaunchActions(phoneNow: () => asked.add(waited));
        await actions.listen();
        expect(actions.addSpendPending.value, isTrue, reason: '$waited');
        expect(actions.takeAddSpend(), opens, reason: '$waited');
        expect(actions.addSpendPending.value, isFalse, reason: '$waited: answered either way');
        expect(actions.takeAddSpendAmount(), opens ? '12,50' : isNull, reason: '$waited');
      }
    });

    test("no time from the phone (an older build), and every Add but Siri's: no age, as before", () async {
      final muchLater = DateTime.utc(2030);
      answer(voiceAddSpendAction, '12,50');
      final older = PlatformLaunchActions(phoneNow: () => muchLater);
      await older.listen();
      expect(older.takeAddSpend(), isTrue);
      for (final action in [addSpendAction, widgetAddSpendAction]) {
        answer(action, null, askedAt: 0);
        final other = PlatformLaunchActions(phoneNow: () => muchLater);
        await other.listen();
        expect(other.takeAddSpend(), isTrue, reason: action);
      }
      final reminder = PlatformLaunchActions(phoneNow: () => muchLater);
      reminder.askAddSpend();
      expect(reminder.takeAddSpend(), isTrue);
    });

    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

    test("voice: Add asked, with the amount said, once; and the app lock comes back first", () async {
      answer(voiceAddSpendAction, '12,50');
      var locked = 0;
      final actions = PlatformLaunchActions(onFromWidget: () => locked++);
      await actions.listen();
      expect(actions.addSpendPending.value, isTrue);
      expect(locked, 1, reason: 'the lock first, as from the widget');
      expect(actions.takeAddSpend(), isTrue);
      expect(actions.takeAddSpendAmount(), '12,50');
      expect(actions.takeAddSpendAmount(), isNull, reason: 'once');
    });

    test('the shortcut, the widget and the reminder bring no amount', () async {
      answer(addSpendAction, '99');
      final shortcut = PlatformLaunchActions();
      await shortcut.listen();
      expect(shortcut.takeAddSpend(), isTrue);
      expect(shortcut.takeAddSpendAmount(), isNull);

      answer(widgetAddSpendAction, '99');
      var locked = 0;
      final widget = PlatformLaunchActions(onFromWidget: () => locked++);
      await widget.listen();
      expect(locked, 1, reason: 'the lock first, as from the widget');
      expect(widget.takeAddSpend(), isTrue);
      expect(widget.takeAddSpendAmount(), isNull, reason: "the widget's +");

      answer(voiceAddSpendAction, '12,50');
      final reminder = PlatformLaunchActions();
      await reminder.listen();
      reminder.askAddSpend();
      expect(reminder.takeAddSpendAmount(), isNull, reason: "the reminder's Add, asked after, has none");
    });
  });

  group('iOS: the intent and its phrases', () {
    String read(String path) => File(path).readAsStringSync();
    const intent = 'ios/Runner/AddSpendIntent.swift';

    test('the intent and AppDelegate use the names Dart does', () {
      final swift = read(intent);
      final delegate = read('ios/Runner/AppDelegate.swift');
      expect(swift, contains('"$voiceAddSpendAction"'));
      expect(delegate, contains('"$takeLaunchActionMethod"'));
      expect(delegate, contains('"$takeLaunchAmountMethod"'));
      expect(delegate, contains('"$launchActionMethod"'));
    });

    test("Siri's Add carries when it was asked, stamped before Flutter hears of it and taken once", () {
      final swift = read(intent);
      final delegate = read('ios/Runner/AppDelegate.swift');
      expect(delegate, contains('"$takeLaunchAskedAtMethod"'));
      expect(delegate, contains('result(LaunchAction.takeAskedAt())'));
      final askBody = RegExp(r'static func ask\(_ action: String, amount: String\?\) \{[\s\S]*?\n  \}');
      final ask = askBody.firstMatch(swift)![0]!;
      const stamp = 'askedAt = Int64(Date().timeIntervalSince1970 * 1000)';
      expect(ask, contains(stamp));
      expect(ask.indexOf(stamp), lessThan(ask.indexOf('onAsk?()')));
      final takeBody = RegExp(r'static func takeAskedAt\(\) -> Int64\? \{[\s\S]*?\n  \}');
      final take = takeBody.firstMatch(swift)![0]!;
      expect(take, contains('askedAt = nil'));
    });

    test('one parameter, the amount as said (text), and nothing else handed over; the phone unlocked first', () {
      final swift = read(intent);
      expect(RegExp(r'@Parameter\(').allMatches(swift), hasLength(1));
      // Asked by Siri ("How much?") before the app opens: a required String.
      expect(RegExp(r'var amount: String\s*$', multiLine: true).hasMatch(swift), isTrue);
      expect(swift, contains('.requiresLocalDeviceAuthentication'));
      expect(swift, isNot(contains('URLSession')), reason: 'no network: on the phone');
      expect(swift, isNot(contains('Double')), reason: 'never a float for money');
    });

    test('Siri asks with the app in the background; the app opens only after, from perform()', () {
      final swift = read(intent);
      // Not opened to run it: nothing of the app shows while Siri asks.
      expect(swift, contains('static var openAppWhenRun: Bool = false'));
      expect(swift, isNot(contains('openAppWhenRun: Bool = true')));
      // iOS 26 and later: in the background, then to the front.
      final modes = RegExp(r'@available\(iOS 26\.0, \*\)\s*static var supportedModes: IntentModes \{\s*\[\.background, \.foreground\(\.dynamic\)\]\s*\}');
      expect(modes.hasMatch(swift), isTrue);
      final perform = RegExp(r'func perform\(\)[\s\S]*?\n  \}\n').firstMatch(swift)![0]!;
      const ask = 'LaunchAction.ask(LaunchAction.voiceAddSpend, amount: amount)';
      // iOS 26: to the front first, then handed over.
      final front = perform.indexOf('try await continueInForeground(alwaysConfirm: false)');
      expect(front, greaterThan(0));
      expect(perform.indexOf(ask), greaterThan(front));
      expect(RegExp(RegExp.escape(ask)).allMatches(perform), hasLength(1));
      // iOS 16.4 to 18: handed over only in the continuation, once the app
      // is in front; before 16.4, after the 16.4 branch.
      const asked = 'LaunchAction.ask(LaunchAction.voiceAddSpend, amount: said)';
      final continued = RegExp(r'throw needsToContinueInForegroundError \{\s*' + RegExp.escape(asked) + r'\s*\}').firstMatch(perform);
      expect(continued, isNotNull);
      final saids = RegExp(RegExp.escape(asked)).allMatches(perform).toList();
      expect(saids, hasLength(2));
      expect(saids[1].start, greaterThan(continued!.end));
      expect(swift, contains('@available(iOS 16.4, *)\nextension AddSpendIntent: ForegroundContinuableIntent {}'));
    });

    test('three phrases, each with the app name and no parameter, in all five languages', () {
      final swift = read(intent);
      final english = RegExp(r'"([^"]*\\\(\.applicationName\)[^"]*)"').allMatches(swift).map((m) => m[1]!).toList();
      expect(english, hasLength(3));
      // As the catalog writes them: the placeholder as ${applicationName}.
      final keys = [for (final p in english) p.replaceAll(r'\(.applicationName)', r'${applicationName}')];
      for (final language in ['en', 'de', 'es', 'fr', 'pt']) {
        final strings = read('ios/Runner/$language.lproj/AppShortcuts.strings');
        final pairs = {
          for (final m in RegExp(r'^"([^"]+)"\s*=\s*"([^"]+)";\s*$', multiLine: true).allMatches(strings)) m[1]!: m[2]!,
        };
        expect(pairs.keys.toSet(), keys.toSet(), reason: language);
        for (final phrase in pairs.values) {
          expect(r'${applicationName}'.allMatches(phrase), hasLength(1), reason: '$language: $phrase');
          expect(RegExp(r'\$\{').allMatches(phrase), hasLength(1), reason: '$language: no other parameter');
        }
      }
    });

    test("the intent's title, its amount and Siri's question, in all five languages, in the app's own words", () {
      final words = {
        'en': ('Add a spend', 'Amount', 'How much?'),
        'de': ('Ausgabe hinzufügen', 'Betrag', 'Wie viel?'),
        'es': ('Agregar gasto', 'Cantidad', '¿Cuánto?'),
        // French's "?" after a no-break space, written as its escape.
        'fr': ('Ajouter une dépense', 'Montant', r'Combien\U00A0?'),
        'pt': ('Adicionar gasto', 'Valor', 'Quanto?'),
      };
      for (final MapEntry(key: language, value: (title, amount, question)) in words.entries) {
        final strings = read('ios/Runner/$language.lproj/Localizable.strings');
        expect(strings, contains('"Add a spend" = "$title";'), reason: language);
        expect(strings, contains('"Amount" = "$amount";'), reason: language);
        expect(strings, contains('"How much?" = "$question";'), reason: language);
        expect(strings, isNot(contains('\u00a0')), reason: '$language: escapes only, no hidden characters');
      }
    });
  });
}
