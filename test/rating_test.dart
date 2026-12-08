import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/core/local_day.dart';
import 'package:piggybow/core/local_prefs.dart';
import 'package:piggybow/features/add/entry_sheet.dart';
import 'package:piggybow/features/rating/rating_prompt.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/summary/noted_days.dart';
import 'package:piggybow/wants/want.dart';

import 'app_lock_test.dart' show FakeBiometrics;
import 'helpers.dart';

/// The store's rating prompt: when it asks (a goal reached, the 30th noted
/// day), that it asks after the moment's own screen, the two dates it keeps,
/// and that a failure on its channel stays silent. The channel is answered
/// here, and records each call.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(reviewChannel);
  late List<String> calls;

  /// Thrown by the channel instead of an answer, when set.
  Object? failure;

  /// Runs at each call: a widget test notes what is on screen then.
  void Function()? onCall;

  setUp(() {
    calls = [];
    failure = null;
    onCall = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          onCall?.call();
          final f = failure;
          if (f != null) throw f;
          return null;
        });
  });

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  group('the prompt', () {
    late MemoryLocalPrefs prefs;
    late MovableClock clock;
    late LocalDay localDay;

    setUp(() async {
      prefs = MemoryLocalPrefs();
      // 2 October 2026, 08:30 in Bangkok.
      clock = MovableClock(DateTime.utc(2026, 10, 2, 1, 30));
      localDay = LocalDay(clock: clock, device: FakeDevice());
      await localDay.refresh();
    });

    RatingPrompt prompt({AppLock? lock}) => RatingPrompt(
      prefs: prefs,
      clock: clock,
      localDay: localDay,
      lock: lock,
    );

    test('the first run keeps the day the app was first seen, once', () async {
      await prompt().noteFirstSeen();
      clock.now = DateTime.utc(2026, 10, 20);
      await prompt().noteFirstSeen();
      expect(prefs.ratingFirstSeen, '2026-10-02');
      expect(prefs.ratingLastAsked, isNull);
      expect(calls, isEmpty);
    });

    test('a goal reached, 14 days on: the store asked, and the day kept', () async {
      prefs.ratingFirstSeen = '2026-09-18';
      await prompt().goalReached();
      expect(calls, [requestReviewMethod]);
      expect(prefs.ratingLastAsked, '2026-10-02');
    });

    test('too new, or asked within 90 days: nothing asked, nothing kept', () async {
      prefs.ratingFirstSeen = '2026-09-19'; // 13 days ago
      await prompt().goalReached();
      prefs
        ..ratingFirstSeen = '2026-01-01'
        ..ratingLastAsked = '2026-07-05'; // 89 days ago
      await prompt().goalReached();
      expect(calls, isEmpty);
      expect(prefs.ratingLastAsked, '2026-07-05');
    });

    test('only the 30th noted day asks; the days after it never do', () async {
      prefs.ratingFirstSeen = '2026-01-01';
      final rating = prompt();
      await rating.entryAdded(notedDays: 29);
      await rating.entryAdded(notedDays: 31);
      expect(calls, isEmpty);
      await rating.entryAdded(notedDays: 30);
      await rating.entryAdded(notedDays: 30); // another entry that day
      expect(calls, [requestReviewMethod], reason: 'once: the day is kept');
    });

    test('no first seen yet (after Delete everything): the moment keeps '
        'today, and asks nothing', () async {
      await prompt().goalReached();
      expect(calls, isEmpty);
      expect(prefs.ratingFirstSeen, '2026-10-02');
    });

    test('a failure on the channel stays silent, counts as asked, and is '
        'never retried', () async {
      prefs.ratingFirstSeen = '2026-01-01';
      failure = PlatformException(code: 'unavailable');
      final rating = prompt();
      await expectLater(rating.goalReached(), completes);
      expect(prefs.ratingLastAsked, '2026-10-02');
      await rating.goalReached();
      expect(calls, [requestReviewMethod]);
    });

    test('no channel at all (another platform): silent too', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      prefs.ratingFirstSeen = '2026-01-01';
      await expectLater(prompt().goalReached(), completes);
      expect(prefs.ratingLastAsked, '2026-10-02');
    });

    test('nothing is asked while the app lock covers the app', () async {
      prefs.ratingFirstSeen = '2026-01-01';
      final lock = AppLock(
        store: MemorySecretStore(),
        biometrics: FakeBiometrics()..has = false,
        firstRun: MemoryFirstRunMarker(),
        iterations: 50,
      );
      await lock.setPin('2468');
      lock.lockNow();
      expect(lock.locked, isTrue);
      await prompt(lock: lock).goalReached();
      expect(calls, isEmpty);
      expect(prefs.ratingLastAsked, isNull);
    });

    test("the prefs' clear (Delete everything's) takes the two dates too", () async {
      prefs
        ..ratingFirstSeen = '2026-01-01'
        ..ratingLastAsked = '2026-07-05';
      await prefs.clear();
      expect(prefs.ratingFirstSeen, isNull);
      expect(prefs.ratingLastAsked, isNull);
    });
  });

  test("noted days, ever: one per day with the person's own entries; a "
      "repeat's don't count", () {
    Entry entry(String day, {bool auto = false}) => Entry(
      id: '$day-$auto',
      type: EntryType.spent,
      amountMinor: 100,
      currency: 'THB',
      localDate: day,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      auto: auto,
    );
    expect(
      ownNotedDaysEver([
        entry('2026-09-01'),
        entry('2026-09-01'),
        entry('2026-09-02'),
        entry('2026-09-03', auto: true),
      ]),
      2,
    );
    expect(ownNotedDaysEver(const []), 0);
  });

  group('the happy moments', () {
    /// A tall phone (360 x 1600 dp), so all of Home is built at once.
    void tallPhone(WidgetTester tester) {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
      addTearDown(tester.view.reset);
    }

    /// Frames until [done], or two seconds of them (the journal answers over
    /// a few frames).
    Future<void> settle(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 40 && !done(); i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
    }

    /// The app on Home, with [days] days noted before today (2 October),
    /// the last on 1 October; then [seed], if any.
    Future<TestApp> openWithDays(
      WidgetTester tester,
      int days, {
      Future<void> Function(TestApp app)? seed,
    }) async {
      tallPhone(tester);
      final app = TestApp()..prefs.ratingFirstSeen = '2026-09-01';
      await tester.runAsync(app.openJournal);
      await tester.runAsync(() async {
        for (var i = 1; i <= days; i++) {
          await app.journal.addEntry(
            type: EntryType.spent,
            amountMinor: 100,
            currency: 'THB',
            localDate: wireDate(addDays(DateTime(2026, 10, 2), -i)),
            category: SpendCategory.food,
          );
        }
        await seed?.call(app);
      });
      await app.pump(tester);
      return app;
    }

    Future<void> addSpend(WidgetTester tester) async {
      await tester.tapId('home-add');
      await tester.enterId('add-amount', '50');
      await tester.tapId('add-cat-food');
      await tester.tapId('add-submit');
    }

    testWidgets('a goal reached: nothing asked over the celebration; asked once '
        'it is closed and gone', (tester) async {
      tallPhone(tester);
      final app = TestApp()..prefs.ratingFirstSeen = '2026-09-01';
      var celebrationGone = false;
      onCall = () => celebrationGone = byId('goal-done-screen').evaluate().isEmpty;
      await tester.runAsync(app.openJournal);
      await tester.runAsync(() async {
        final t = DateTime.utc(2026, 9, 20);
        await app.journal.putGoal(
          Goal(id: 'g1', name: 'Bike', targetMinor: 1000, createdAt: t, updatedAt: t),
        );
        await app.journal.addEntry(
          type: EntryType.saved,
          amountMinor: 1000,
          currency: 'THB',
          localDate: '2026-10-01',
        );
      });
      await app.pump(tester);
      await tester.pumpAndSettle();
      expect(byId('goal-done-screen'), findsOneWidget);
      expect(calls, isEmpty, reason: 'the moment stays the person''s');
      await tester.tap(byId('goal-done-close'));
      await settle(tester, () => calls.isNotEmpty);
      expect(calls, [requestReviewMethod]);
      expect(celebrationGone, isTrue);
      expect(app.prefs.ratingLastAsked, '2026-10-02');
    });

    testWidgets('a goal reached, then "Start a new goal": nothing asked', (tester) async {
      tallPhone(tester);
      final app = TestApp()..prefs.ratingFirstSeen = '2026-09-01';
      await tester.runAsync(app.openJournal);
      await tester.runAsync(() async {
        final t = DateTime.utc(2026, 9, 20);
        await app.journal.putGoal(
          Goal(id: 'g1', name: 'Bike', targetMinor: 1000, createdAt: t, updatedAt: t),
        );
        await app.journal.addEntry(
          type: EntryType.saved,
          amountMinor: 1000,
          currency: 'THB',
          localDate: '2026-10-01',
        );
      });
      await app.pump(tester);
      await tester.pumpAndSettle();
      await tester.tap(byId('goal-done-new'));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      expect(app.prefs.ratingLastAsked, isNull);
    });

    testWidgets('the 30th noted day: asked once the Add sheet is gone; '
        'another entry that day asks nothing more', (tester) async {
      final app = await openWithDays(tester, 29);
      var sheetGone = false;
      onCall = () => sheetGone = find.byType(EntrySheet).evaluate().isEmpty;
      await addSpend(tester);
      await settle(tester, () => calls.isNotEmpty);
      expect(calls, [requestReviewMethod]);
      expect(sheetGone, isTrue);
      expect(app.prefs.ratingLastAsked, '2026-10-02');

      await addSpend(tester);
      await settle(tester, () => false);
      expect(calls, hasLength(1));
    });

    testWidgets('the 30th noted day from the wait list\'s "Yes, add it": the '
        'want answered, and asked once the Add sheet is gone', (tester) async {
      final app = await openWithDays(
        tester,
        29,
        seed: (app) => app.journal.addWant(
          name: 'Boots',
          amountMinor: 120000,
          currency: 'THB',
          waitDays: 1,
          today: '2026-10-01',
        ),
      );
      var sheetGone = false;
      onCall = () => sheetGone = find.byType(EntrySheet).evaluate().isEmpty;
      await settle(tester, () => byId('home-want').evaluate().isNotEmpty);
      await tester.tapId('home-want-yes');
      await settle(tester, () => byId('add-amount').evaluate().isNotEmpty);
      await tester.tapId('add-cat-shopping');
      await tester.tapId('add-submit');
      await settle(tester, () => calls.isNotEmpty);
      expect(calls, [requestReviewMethod]);
      expect(sheetGone, isTrue);
      expect(app.prefs.ratingLastAsked, '2026-10-02');
      final want = (await tester.runAsync(app.journal.wants))!.single;
      expect(want.status, WantStatus.added, reason: 'the want answered too');
    });

    for (final (day, name) in [(29, '29th'), (31, '31st')]) {
      testWidgets('the $name noted day asks nothing', (tester) async {
        await openWithDays(tester, day - 1);
        await addSpend(tester);
        await settle(tester, () => false);
        expect(find.text('Added'), findsOneWidget, reason: 'the entry was added');
        expect(calls, isEmpty);
      });
    }
  });

  group('the three sides', () {
    test('Android: the same names, Play In-App Review, pinned exactly', () {
      final kotlin = File(
        'android/app/src/main/kotlin/com/burrowsoft/piggybow/PiggybowActivity.kt',
      ).readAsStringSync();
      expect(kotlin, contains('REVIEW_CHANNEL = "$reviewChannel"'));
      expect(kotlin, contains('REQUEST_REVIEW = "$requestReviewMethod"'));
      expect(kotlin, contains('ReviewManagerFactory.create(this)'));
      expect(kotlin, contains('requestReviewFlow()'));
      expect(kotlin, contains('launchReviewFlow(this, info)'));
      // What a tester reads from logcat: one line per step, in debug builds
      // only, and nothing about the person.
      expect(
        kotlin,
        contains(
          'if ((applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0) Log.i("Piggybow", line)',
        ),
      );
      for (final line in ['review: asked', 'review: flow unavailable', 'review: flow done']) {
        expect(kotlin, contains('reviewLog("$line")'), reason: line);
      }
      expect(RegExp(r'Log\.[a-z]\(').allMatches(kotlin), hasLength(1), reason: 'only reviewLog logs');
      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(
        gradle,
        contains('implementation("com.google.android.play:review:2.0.2")'),
      );
      expect('com.google.android.play:'.allMatches(gradle), hasLength(1));
    });

    test('iPhone: the same names, on the implicit engine, StoreKit on iOS 16+ '
        'and before it', () {
      final swift = File('ios/Runner/AppDelegate.swift').readAsStringSync();
      expect(swift, contains('name: "$reviewChannel"'));
      expect(swift, contains('call.method == "$requestReviewMethod"'));
      expect(swift, contains('engineBridge.applicationRegistrar.messenger()'));
      expect(swift, contains('#available(iOS 16.0, *)'));
      expect(swift, contains('AppStore.requestReview(in: scene)'));
      // The app still runs on iOS 15: the older request stays while it does.
      final targets = RegExp(r'IPHONEOS_DEPLOYMENT_TARGET = ([\d.]+);')
          .allMatches(
            File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync(),
          )
          .map((m) => double.parse(m[1]!));
      if (targets.any((t) => t < 16)) {
        expect(swift, contains('SKStoreReviewController.requestReview(in: scene)'));
      }
    });
  });
}
