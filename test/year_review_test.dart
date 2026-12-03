import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/features/review/year_share.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/money/money.dart';
import 'package:piggybow/router.dart';
import 'package:share_plus/share_plus.dart' show XFile;

import 'helpers.dart';

/// Feature 45 on the phone: Home's card from 1 December with ten entries in
/// the year, "Not now" and the row in Me; the cards, tap or swipe or the
/// arrows, never on their own; the share card, amounts hidden at first and
/// never a category, handed to the share sheet as a PNG.
void main() {
  /// 08:30 on 2 December 2026 in Bangkok.
  final december = DateTime.utc(2026, 12, 2, 1, 30);

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// [n] spends in June 2026, one a day from the 1st; the first [worth] of
  /// them in Fun & going out, worth it.
  Future<void> spends(TestApp app, int n, {int worth = 0}) async {
    for (var d = 1; d <= n; d++) {
      await app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 1000,
        currency: 'THB',
        localDate: '2026-06-${'$d'.padLeft(2, '0')}',
        category: d <= worth ? SpendCategory.fun : SpendCategory.food,
        feeling: d <= worth ? Feeling.worthIt : null,
      );
    }
  }

  Future<void> save(TestApp app, int minor) => app.journal.addEntry(
    type: EntryType.saved,
    amountMinor: minor,
    currency: 'THB',
    localDate: '2026-06-20',
    noGoal: true,
  );

  Future<TestApp> open(
    WidgetTester tester, {
    required DateTime now,
    required Future<void> Function(TestApp app) seed,
    String? location,
    String? pigName,
  }) async {
    final app = TestApp(clock: MovableClock(now));
    app.prefs.pigName = pigName;
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() => seed(app));
    await app.pump(tester, location: location);
    await settle(
      tester,
      byId(location == ReviewRoutes.review ? 'yir-card-intro' : 'home-idea'),
    );
    return app;
  }

  group("Home's card", () {
    testWidgets("from 1 December with ten entries: right above Today's idea", (
      tester,
    ) async {
      // 00:30 on 1 December in Bangkok, still 30 November in UTC.
      await open(
        tester,
        now: DateTime.utc(2026, 11, 30, 17, 30),
        seed: (app) => spends(app, 10),
      );
      await tester.revealId('home-year-review');
      expect(find.text('Your 2026 with your pig'), findsOneWidget);
      expect(find.text('Take a look back'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);
      // Home builds what's near the screen: Today's idea, right below, is
      // revealed too, and the card stays built above it.
      await tester.revealId('home-idea');
      expect(
        tester.getTopLeft(byId('home-year-review')).dy,
        lessThan(tester.getTopLeft(byId('home-idea')).dy),
        reason: "above Today's idea",
      );
    });

    testWidgets("on 15 January it's the year before, with the pig's name", (
      tester,
    ) async {
      await open(
        tester,
        now: DateTime.utc(2027, 1, 15, 1, 30),
        seed: (app) => spends(app, 10),
        pigName: 'Mochi',
      );
      await tester.revealId('home-year-review');
      expect(find.text('Your 2026 with Mochi'), findsOneWidget);
    });

    for (final (what, now, entries) in [
      // 23:30 on 30 November in Bangkok.
      ('on 30 November', DateTime.utc(2026, 11, 30, 16, 30), 10),
      ('with nine entries', DateTime.utc(2026, 12, 2, 1, 30), 9),
      // 00:30 on 16 January in Bangkok.
      ('on 16 January', DateTime.utc(2027, 1, 15, 17, 30), 10),
    ]) {
      testWidgets('none $what, and no row in Me, with nothing said', (
        tester,
      ) async {
        await open(tester, now: now, seed: (app) => spends(app, entries));
        await tester.revealId('home-idea');
        expect(byId('home-idea'), findsOneWidget);
        expect(byId('home-year-review'), findsNothing);
        await tester.tapId('tab-me');
        await tester.revealId('me-letters');
        expect(byId('me-year-review'), findsNothing);
      });
    }

    testWidgets('"Not now" puts it away for that year; the row in Me stays '
        'and opens the review', (tester) async {
      final app = await open(
        tester,
        now: december,
        seed: (app) => spends(app, 10),
      );
      await tester.tapId('home-year-review-not-now');
      tester.expectScreen('home-screen');
      expect(byId('home-year-review'), findsNothing);
      expect(await tester.runAsync(app.journal.yearReviewHidden), 2026);

      await tester.tapId('tab-me');
      await tester.tapId('me-year-review');
      await settle(tester, byId('yir-card-intro'));
      tester.expectScreen('yir-screen');
      expect(find.text('Your 2026 with your pig'), findsOneWidget);
      await tester.tapId('yir-close');
      tester.expectScreen('me-screen');

      // Still put away on Home.
      await tester.tapId('tab-home');
      await tester.revealId('home-idea');
      expect(byId('home-year-review'), findsNothing);
    });

    testWidgets('the year put away is a journal setting: Delete everything '
        'clears it', (tester) async {
      final app = TestApp();
      await tester.runAsync(app.openJournal);
      await tester.runAsync(() async {
        expect(await app.journal.yearReviewHidden(), isNull);
        await app.journal.hideYearReview(2026);
        expect(await app.journal.yearReviewHidden(), 2026);
        await app.journal.wipe();
        expect(await app.journal.yearReviewHidden(), isNull);
      });
    });
  });

  group('the cards', () {
    testWidgets('a tap forward, a tap on the first third back, a swipe, the '
        'arrows; nothing moves on by itself; the × closes', (tester) async {
      await open(
        tester,
        now: december,
        seed: (app) async {
          await spends(app, 10);
          await save(app, 50000);
        },
      );
      await tester.tapId('home-year-review-open');
      await settle(tester, byId('yir-card-intro'));
      tester.expectScreen('yir-screen');

      // No auto-advance.
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(byId('yir-card-intro'), findsOneWidget);

      // A tap in the middle goes forward…
      await tester.tap(byId('yir-card-intro'));
      await tester.pumpAndSettle();
      expect(byId('yir-card-noted'), findsOneWidget);
      expect(find.text('You noted 11 things this year.'), findsOneWidget);
      expect(find.text("That's 11 days of looking after your money."), findsOneWidget);

      // …and one on the first third goes back.
      final card = tester.getRect(byId('yir-card-noted'));
      await tester.tapAt(Offset(card.left + 20, card.center.dy));
      await tester.pumpAndSettle();
      expect(byId('yir-card-intro'), findsOneWidget);

      // A swipe, either way.
      await tester.fling(find.byType(PageView), const Offset(-500, 0), 1000);
      await tester.pumpAndSettle();
      expect(byId('yir-card-noted'), findsOneWidget);
      await tester.fling(find.byType(PageView), const Offset(500, 0), 1000);
      await tester.pumpAndSettle();
      expect(byId('yir-card-intro'), findsOneWidget);

      // The arrows; none back from the first, none on from the last.
      IconButton arrow(String id) => tester.widget<IconButton>(
        find.descendant(of: byId(id), matching: find.byType(IconButton)),
      );
      expect(arrow('yir-back').onPressed, isNull);
      await tester.tapId('yir-next');
      expect(byId('yir-card-noted'), findsOneWidget);
      await tester.tapId('yir-next');
      expect(byId('yir-card-saved'), findsOneWidget);
      expect(
        find.text('You put aside ${formatMoney(50000, 'THB', 'en_US')}.'),
        findsOneWidget,
      );
      await tester.tapId('yir-back');
      expect(byId('yir-card-noted'), findsOneWidget);
      await tester.tapId('yir-next');
      await tester.tapId('yir-next');
      expect(byId('yir-card-thanks'), findsOneWidget);
      expect(find.text('Thank you for a lovely year.'), findsOneWidget);
      expect(find.text("I'll be here in 2027."), findsOneWidget);
      expect(arrow('yir-next').onPressed, isNull);
      // A tap forward on the last card (away from its buttons) stays there.
      final last = tester.getRect(byId('yir-card-thanks'));
      await tester.tapAt(Offset(last.right - 20, last.top + 4));
      await tester.pumpAndSettle();
      expect(byId('yir-card-thanks'), findsOneWidget);

      await tester.tapId('yir-close');
      expect(byId('yir-screen'), findsNothing);
      tester.expectScreen('home-screen');
    });

    testWidgets('Done on the last card closes it too', (tester) async {
      await open(
        tester,
        now: december,
        location: ReviewRoutes.review,
        seed: (app) => spends(app, 10),
      );
      // Only the first, the things noted and the thanks: no facts to show.
      await tester.tapId('yir-next');
      await tester.tapId('yir-next');
      expect(byId('yir-card-thanks'), findsOneWidget);
      expect(byId('yir-card-saved'), findsNothing);
      await tester.tapId('yir-done');
      expect(byId('yir-screen'), findsNothing);
      tester.expectScreen('home-screen');
    });

    testWidgets('outside its days, a link opens only the ×', (tester) async {
      await open(
        tester,
        now: DateTime.utc(2026, 10, 2, 1, 30),
        location: ReviewRoutes.review,
        seed: (app) => spends(app, 10),
      );
      await tester.pumpAndSettle();
      tester.expectScreen('yir-screen');
      expect(byId('yir-card-intro'), findsNothing);
      await tester.tapId('yir-close');
      tester.expectScreen('home-screen');
    });
  });

  group('the share card', () {
    late Directory cache;
    late List<(String name, String? type, List<int> bytes)> shared;

    setUp(() {
      cache = Directory.systemTemp.createTempSync('pb_year');
      shared = [];
      YearShareHooks.current = YearShareHooks(
        render: (_) async => const [137, 80, 78, 71, 13, 10, 26, 10],
        share: (XFile file) async =>
            shared.add((file.name, file.mimeType, File(file.path).readAsBytesSync())),
        cache: () async => cache,
      );
      addTearDown(() {
        YearShareHooks.current = const YearShareHooks();
        cache.deleteSync(recursive: true);
      });
    });

    /// The review on its last card's share preview: eleven entries, four
    /// worth it in Fun & going out, ฿500.00 put aside.
    Future<void> preview(WidgetTester tester) async {
      await open(
        tester,
        now: december,
        location: ReviewRoutes.review,
        seed: (app) async {
          await spends(app, 10, worth: 4);
          await save(app, 50000);
        },
      );
      for (var i = 0; i < 4; i++) {
        await tester.tapId('yir-next');
      }
      expect(byId('yir-card-thanks'), findsOneWidget);
      await tester.tapId('yir-share');
      await settle(tester, byId('yir-share-screen'));
    }

    Finder onCard(String text) => find.descendant(
      of: byId('yir-share-card'),
      matching: find.textContaining(text),
    );

    testWidgets('amounts hidden at first, "Show amounts" adds what was put '
        'aside, and never a category', (tester) async {
      await preview(tester);
      final saved = formatMoney(50000, 'THB', 'en_US');
      expect(onCard('2026 with your pig'), findsOneWidget);
      expect(onCard('You noted 11 things this year.'), findsOneWidget);
      expect(onCard(saved), findsNothing);
      expect(onCard('Fun & going out'), findsNothing);
      final toggle = find.descendant(
        of: byId('yir-share-amounts'),
        matching: find.byType(SwitchListTile),
      );
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

      await tester.tapId('yir-share-amounts');
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      expect(onCard('You put aside $saved.'), findsOneWidget);
      expect(onCard('Fun & going out'), findsNothing);

      await tester.tapId('yir-share-amounts');
      expect(onCard(saved), findsNothing);

      // The × goes back to the last card.
      await tester.tapId('yir-share-close');
      expect(byId('yir-share-screen'), findsNothing);
      expect(byId('yir-card-thanks'), findsOneWidget);
    });

    testWidgets('nothing put aside: no switch, and no amount', (tester) async {
      await open(
        tester,
        now: december,
        location: ReviewRoutes.review,
        seed: (app) => spends(app, 10),
      );
      await tester.tapId('yir-next');
      await tester.tapId('yir-next');
      await tester.tapId('yir-share');
      await settle(tester, byId('yir-share-screen'));
      tester.expectScreen('yir-share-screen');
      expect(byId('yir-share-amounts'), findsNothing);
      expect(onCard('You noted 10 things this year.'), findsOneWidget);
    });

    testWidgets('"Share my year" hands piggybow-2026.png alone to the share '
        'sheet, and the file is gone after', (tester) async {
      await preview(tester);
      await tester.ensureVisible(byId('yir-share-send'));
      await tester.pumpAndSettle();
      await tester.tap(byId('yir-share-send'));
      await tester.pump();
      // The cache folder runs on real time: frames between, up to 6 s.
      final export = Directory('${cache.path}/export');
      for (var i = 0; i < 300; i++) {
        if (shared.isNotEmpty && export.existsSync() && export.listSync().isEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      expect(shared, hasLength(1));
      final (name, type, bytes) = shared.single;
      expect(name, 'piggybow-2026.png');
      expect(type, 'image/png');
      expect(bytes, [137, 80, 78, 71, 13, 10, 26, 10], reason: 'the picture made');
      expect(export.listSync(), isEmpty, reason: 'deleted once the sheet returned');
      tester.expectScreen('yir-share-screen');
    });

    testWidgets('the card is made into a PNG on the phone', (tester) async {
      await preview(tester);
      final card = tester.renderObject<RenderRepaintBoundary>(
        find.byType(YearShareCard),
      );
      final png = await tester.runAsync(() => renderYearCard(card));
      expect(png!.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
      expect(png.length, greaterThan(1000));
    });
  });
}
