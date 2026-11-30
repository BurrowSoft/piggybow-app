import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/features/me/me_actions.dart' show deleteEverything, exportJournal;
import 'package:piggybow/features/plus/fake_plus_store.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';
import 'package:piggybow/features/plus/plus_store.dart';
import 'package:piggybow/features/suggestions/suggestions_screen.dart'
    show helplineDirectoryUrl, suggestionUndoFor;
import 'package:piggybow/suggestions/suggestion.dart';
import 'package:piggybow/suggestions/suggestions.dart';
import 'package:share_plus/share_plus.dart' show XFile;

import '../helpers.dart';

/// Me → Plus → Suggest an idea and "Your suggestions": the paywall without
/// Plus, the dot for a reply not seen, the box and its messages (the text
/// kept on the phone for each but a sent one), the list with the team's
/// replies, ⋮ → Delete, read-only restored ones, the export's second file,
/// and Delete all.
void main() {
  const owned = PlusProof(token: 't1', productId: plusPlayProductId);
  const withPlus = AppConfig(flavor: Flavor.staging, plusEnabled: true);
  const dot = ValueKey('me-suggest-dot');

  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Piggybow',
      packageName: 'com.burrowsoft.piggybow',
      version: '0.1.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  Suggestion sent(String id, {int day = 1, String? reply, bool seen = true}) => Suggestion(
    id: id,
    body: 'Idea number $id, with a few words.',
    createdAt: DateTime.utc(2026, 9, day, 3),
    reply: reply,
    repliedAt: reply == null ? null : DateTime.utc(2026, 9, day + 1, 3),
    seen: seen,
  );

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Future<TestApp> open(
    WidgetTester tester, {
    FakeSuggestions? suggestions,
    bool plusOn = true,
    String location = '/me',
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final app = TestApp(
      config: withPlus,
      plus: PlusEntitlement(
        store: FakePlusStore()..owns = plusOn ? const [owned] : const [],
        hint: MemoryPlusHint(),
        clock: testClock,
      ),
      suggestions: suggestions,
    );
    await tester.runAsync(app.openJournal);
    await app.pump(tester, location: location);
    await settle(tester, byId(location == '/me' ? 'me-happy' : 'suggest-screen'));
    return app;
  }

  Future<void> openScreen(WidgetTester tester) async {
    await tester.tapId('me-suggest');
    await settle(tester, byId('suggest-screen'));
  }

  Finder message(String text) =>
      find.descendant(of: byId('suggest-message'), matching: find.text(text));

  bool sendEnabled(WidgetTester tester) =>
      tester
          .widget<FilledButton>(
            find.descendant(of: byId('suggest-send'), matching: find.byType(FilledButton)),
          )
          .onPressed !=
      null;

  testWidgets('a build without suggestions: no row', (tester) async {
    await open(tester);
    expect(byId('me-plus'), findsOneWidget);
    expect(byId('me-suggest'), findsNothing);
  });

  testWidgets('without Plus, Suggest an idea opens the paywall', (tester) async {
    final s = FakeSuggestions();
    await open(tester, suggestions: s, plusOn: false);
    expect(find.text('Suggest an idea'), findsOneWidget);
    await tester.tapId('me-suggest');
    await settle(tester, byId('plus-screen'));
    tester.expectScreen('plus-screen');
    expect(byId('suggest-screen'), findsNothing);
    expect(s.opens, 0);
  });

  testWidgets('with Plus: the screen, empty; Send waits for some text', (tester) async {
    final s = FakeSuggestions();
    await open(tester, suggestions: s);
    await openScreen(tester);
    expect(s.opens, 1, reason: 'the server is told it was opened');
    expect(find.text('Your suggestions'), findsOneWidget);
    expect(
      find.text('What would make Piggybow better for you? We read every suggestion and write back to you here.'),
      findsOneWidget,
    );
    expect(find.text("This isn't for urgent help."), findsOneWidget);
    expect(find.text('Get help'), findsOneWidget);
    expect(byId('suggest-get-help'), findsOneWidget);
    expect(helplineDirectoryUrl, 'https://findahelpline.com');
    expect(find.text('Sent'), findsNothing);
    expect(byId('suggest-restored-note'), findsNothing, reason: 'nothing restored');
    expect(sendEnabled(tester), isFalse);
    await tester.enterId('suggest-box', '   ');
    expect(sendEnabled(tester), isFalse);
    await tester.enterId('suggest-box', 'A dark theme, please.');
    expect(sendEnabled(tester), isTrue);
  });

  testWidgets('sent: the thanks, the suggestion listed as Sent, the box and its '
      'kept text emptied', (tester) async {
    final s = FakeSuggestions();
    final app = await open(tester, suggestions: s);
    await openScreen(tester);
    await tester.enterId('suggest-box', '  A dark theme, please.  ');
    expect(app.prefs.suggestionDraft, '  A dark theme, please.  ');
    await tester.tapId('suggest-send');
    expect(s.sent, [('A dark theme, please.', 'en')]);
    expect(message("Thanks! We'll write back here."), findsOneWidget);
    expect(find.text('A dark theme, please.'), findsOneWidget);
    expect(find.text('Sent'), findsOneWidget);
    expect(byId('suggest-item-sent-1'), findsOneWidget);
    expect(app.prefs.suggestionDraft, isNull);
    final field = tester.widget<TextField>(
      find.descendant(of: byId('suggest-box'), matching: find.byType(TextField)),
    );
    expect(field.controller!.text, isEmpty);
  });

  for (final (outcome, text) in [
    (SendOutcome.used, "That's 3 for today. Send more tomorrow."),
    (SendOutcome.cap, "We're getting lots of ideas today. Your text is kept; please send it tomorrow."),
    (SendOutcome.off, 'Suggestions are taking a short break. Your text is kept; try again later.'),
    (SendOutcome.offline, "Couldn't send just now. Your text is kept; try again in a moment."),
    (SendOutcome.failed, 'Something went wrong. Please try again.'),
  ]) {
    testWidgets('not sent (${outcome.name}): its line, and the text kept in the '
        'box and on the phone', (tester) async {
      final s = FakeSuggestions(outcome: outcome);
      final app = await open(tester, suggestions: s);
      await openScreen(tester);
      await tester.enterId('suggest-box', 'Bigger numbers on Home.');
      await tester.tapId('suggest-send');
      expect(message(text), findsOneWidget);
      expect(find.text('Sent'), findsNothing);
      expect(find.text('Bigger numbers on Home.'), findsOneWidget, reason: 'still in the box');
      expect(app.prefs.suggestionDraft, 'Bigger numbers on Home.');
      // Typing again puts the line away.
      await tester.enterId('suggest-box', 'Bigger numbers on Home!');
      expect(byId('suggest-message'), findsNothing);
    });
  }

  testWidgets('the kept text comes back after leaving the screen, and after a '
      'restart', (tester) async {
    final s = FakeSuggestions(outcome: SendOutcome.offline);
    final app = await open(tester, suggestions: s);
    await openScreen(tester);
    await tester.enterId('suggest-box', 'Half an idea');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await openScreen(tester);
    expect(find.text('Half an idea'), findsOneWidget);
    // A restart reads the same prefs.
    expect(app.prefs.suggestionDraft, 'Half an idea');
  });

  testWidgets('a reply: the dot on Me until the screen opens; the reply under '
      'its suggestion, from the team, with its date', (tester) async {
    final s = FakeSuggestions(items: [sent('s2', day: 3), sent('s1')]);
    await open(tester, suggestions: s);
    expect(find.byKey(dot), findsNothing);
    s.replyTo('s1', 'Thanks, it is on our list.', DateTime.utc(2026, 9, 2, 3));
    await tester.pumpAndSettle();
    expect(find.byKey(dot), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('New reply')), findsOneWidget);
    await openScreen(tester);
    expect(find.text('From the Piggybow team'), findsOneWidget);
    expect(find.text('Thanks, it is on our list.'), findsOneWidget);
    expect(find.text('Sent'), findsOneWidget, reason: 's2 has no reply yet');
    // Newest first.
    expect(
      tester.getTopLeft(byId('suggest-item-s2')).dy,
      lessThan(tester.getTopLeft(byId('suggest-item-s1')).dy),
    );
    expect(find.textContaining('2026'), findsNWidgets(3), reason: 'two dates and the reply date');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(dot), findsNothing, reason: 'cleared when the screen opened');
  });

  testWidgets('every line a send ends with is announced (a live region)', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final outcome in SendOutcome.values) {
      final s = FakeSuggestions(outcome: outcome);
      await open(tester, suggestions: s, location: '/me/suggestions');
      await tester.enterId('suggest-box', 'Bigger numbers on Home.');
      await tester.tapId('suggest-send');
      expect(
        tester.getSemantics(byId('suggest-message')),
        isSemantics(isLiveRegion: true),
        reason: outcome.name,
      );
    }
    semantics.dispose();
  });

  Future<void> deleteOne(WidgetTester tester, String id) async {
    await tester.tapId('suggest-menu-$id');
    expect(find.text('Delete'), findsOneWidget);
    await tester.tapId('suggest-delete');
  }

  /// Past "Deleted."'s time, its snack bar gone.
  Future<void> windowPasses(WidgetTester tester) async {
    await tester.pump(suggestionUndoFor + const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  testWidgets('⋮ → Delete: gone at once, nothing asked, "Deleted." with Undo; '
      'Undo puts it back and nothing is sent', (tester) async {
    final s = FakeSuggestions(items: [sent('s1')]);
    await open(tester, suggestions: s);
    await openScreen(tester);
    await deleteOne(tester, 's1');
    expect(byId('suggest-item-s1'), findsNothing);
    expect(find.text('Deleted.'), findsOneWidget);
    expect(s.deleted, isEmpty, reason: 'not while Undo is offered');
    await tester.tapId('suggest-undo');
    expect(byId('suggest-item-s1'), findsOneWidget);
    await windowPasses(tester);
    expect(s.deleted, isEmpty);
    expect(s.queued, isEmpty);
    expect(byId('suggest-item-s1'), findsOneWidget);
  });

  testWidgets('without Undo: once its time is up, exactly one delete', (tester) async {
    final s = FakeSuggestions(items: [sent('s1')]);
    await open(tester, suggestions: s);
    await openScreen(tester);
    await deleteOne(tester, 's1');
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Undo'), findsOneWidget, reason: 'still offered at 4 s');
    expect(s.deleted, isEmpty);
    await windowPasses(tester);
    expect(find.text('Deleted.'), findsNothing);
    expect(s.deleted, ['s1']);
    expect(byId('suggest-item-s1'), findsNothing);
  });

  testWidgets("a second Delete while the first's Undo shows: the first goes when "
      'its snack bar is replaced, the second after its own time', (tester) async {
    final s = FakeSuggestions(items: [sent('s2', day: 3), sent('s1')]);
    await open(tester, suggestions: s);
    await openScreen(tester);
    await deleteOne(tester, 's1');
    await tester.pump(const Duration(seconds: 1));
    await deleteOne(tester, 's2');
    await tester.pumpAndSettle();
    expect(s.deleted, ['s1']);
    expect(find.text('Deleted.'), findsOneWidget);
    await windowPasses(tester);
    expect(s.deleted, ['s1', 's2']);
  });

  testWidgets('no connection when its time is up: the delete is queued', (tester) async {
    final s = FakeSuggestions(items: [sent('s1')]);
    await open(tester, suggestions: s);
    await openScreen(tester);
    await deleteOne(tester, 's1');
    s.offline = true;
    await windowPasses(tester);
    expect(s.queued, ['s1']);
    expect(s.deleted, isEmpty);
    expect(byId('suggest-item-s1'), findsNothing);
  });

  testWidgets('leaving the screen while Undo shows: the delete is for good', (tester) async {
    final s = FakeSuggestions(items: [sent('s1')]);
    await open(tester, suggestions: s);
    await openScreen(tester);
    await deleteOne(tester, 's1');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(s.deleted, ['s1']);
    await windowPasses(tester);
    expect(s.deleted, ['s1'], reason: 'once only');
  });

  testWidgets('with TalkBack or VoiceOver on, Undo stays until it is used', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final s = FakeSuggestions(items: [sent('s1')]);
    await open(tester, suggestions: s);
    await openScreen(tester);
    await deleteOne(tester, 's1');
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget, reason: 'no time limit');
    expect(s.deleted, isEmpty);
    await tester.tapId('suggest-undo');
    expect(byId('suggest-item-s1'), findsOneWidget);
    expect(s.deleted, isEmpty);
  });

  testWidgets('restored from a backup: shown to read, with no ⋮ and no dot', (tester) async {
    final s = FakeSuggestions(
      items: [sent('mine', day: 5)],
      kept: [sent('old', reply: 'Hello from before.', seen: false)],
    );
    await open(tester, suggestions: s);
    expect(find.byKey(dot), findsNothing);
    await openScreen(tester);
    expect(byId('suggest-item-old'), findsOneWidget);
    expect(find.text('Hello from before.'), findsOneWidget);
    expect(byId('suggest-menu-old'), findsNothing);
    expect(byId('suggest-menu-mine'), findsOneWidget);
    // Said once, above them.
    expect(find.text("Restored from a backup. These can't be deleted here."), findsOneWidget);
    expect(
      tester.getTopLeft(byId('suggest-restored-note')).dy,
      lessThan(tester.getTopLeft(byId('suggest-item-old')).dy),
    );
    expect(
      tester.getTopLeft(byId('suggest-restored-note')).dy,
      greaterThan(tester.getTopLeft(byId('suggest-item-mine')).dy),
    );
    // A new one can still be sent, from this phone.
    await tester.enterId('suggest-box', 'Something new.');
    expect(sendEnabled(tester), isTrue);
  });

  group('export and Delete all', () {
    late Directory cache;
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    setUp(() {
      cache = Directory.systemTemp.createTempSync('pb_suggest');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProvider, (call) async => cache.path);
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProvider, null);
      cache.deleteSync(recursive: true);
    });

    testWidgets('Export my data: suggestions.csv next to the entries file, '
        'only when there are suggestions; both deleted after', (tester) async {
      final app = TestApp();
      await tester.runAsync(app.openJournal);
      await app.pump(tester);
      var names = <String>[];
      final texts = <String>[];
      final bytes = <List<int>>[];
      final paths = <String>[];
      Future<void> share(List<XFile> files) async {
        for (final f in files) {
          names.add(f.name);
          paths.add(f.path);
          final read = await f.readAsBytes();
          bytes.add(read);
          texts.add(utf8.decode(read));
        }
      }

      await tester.runAsync(
        () => exportJournal(app.services, cache: () async => cache, share: share),
      );
      expect(names, ['piggybow-2026-10-02.csv'], reason: 'none yet: no second file');
      names = [];
      texts.clear();
      await tester.runAsync(() async {
        await app.journal.setSuggestions([
          sent('s1', reply: 'Thanks, "noted", on our list.'),
          sent('s2', day: 3),
        ]);
        await app.journal.setKeptSuggestions([
          Suggestion(
            id: 'old',
            body: 'From another phone.',
            createdAt: DateTime.utc(2026, 8, 30, 3),
          ),
        ]);
      });
      await tester.runAsync(
        () => exportJournal(app.services, cache: () async => cache, share: share),
      );
      expect(names, ['piggybow-2026-10-02.csv', 'suggestions.csv']);
      final csv = texts.last;
      // The UTF-8 BOM opens the file (a decoder drops it from the text).
      expect(bytes.last.take(3), [0xEF, 0xBB, 0xBF]);
      expect(csv.split('\r\n'), [
        'date,suggestion,reply,reply_date',
        '2026-09-03,"Idea number s2, with a few words.",,',
        '2026-09-01,"Idea number s1, with a few words.","Thanks, ""noted"", on our list.",2026-09-02',
        '2026-08-30,From another phone.,,',
        '',
      ]);
      for (final p in paths) {
        expect(File(p).existsSync(), isFalse, reason: 'deleted after: $p');
      }
    });

    testWidgets("Delete all: the suggestions' id forgotten first, the phone's "
        'copy and the kept text erased', (tester) async {
      final s = FakeSuggestions(items: [sent('s1')]);
      final app = TestApp(suggestions: s);
      await tester.runAsync(app.openJournal);
      await tester.runAsync(() => app.journal.setSuggestions([sent('s1')]));
      await app.pump(tester);
      await app.prefs.setSuggestionDraft('Half an idea');
      await tester.runAsync(
        () => deleteEverything(app.services, app.session, cache: () async => cache),
      );
      await tester.pumpAndSettle();
      expect(s.erased, ['begin', 'end']);
      expect(s.items.value, isEmpty);
      expect(await tester.runAsync(app.journal.suggestions), isEmpty);
      expect(app.prefs.suggestionDraft, isNull);
    });
  });
}
