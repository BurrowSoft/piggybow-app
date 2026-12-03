import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/features/plus/fake_plus_store.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';
import 'package:piggybow/features/plus/plus_store.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';

import 'helpers.dart';

/// The month calendar's screens (feature 36, Plus): Timeline's view toggle
/// (the paywall without Plus, none in a build without it), the month with
/// its arrows, each day as one spoken button, the marks (noted, "Nothing
/// today", the feelings, today) and none on a plain day, the legend, and
/// the day's sheet. (Tests run on Friday 2 October 2026.)
void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  const owned = PlusProof(token: 't1', productId: plusPlayProductId);

  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Piggybow',
      packageName: 'com.burrowsoft.piggybow',
      version: '0.1.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Finder textIn(String id, String text) =>
      find.descendant(of: byId(id), matching: find.text(text));

  Finder keyIn(String id, String key) =>
      find.descendant(of: byId(id), matching: find.byKey(ValueKey(key)));

  /// Spends on 1 October (two worth it, one not sure, one with no feeling)
  /// and a save; 2 October marked "Nothing today"; 15 September a spend.
  Future<void> month(TestApp app) async {
    Future<void> spend(String day, int minor, [Feeling? feeling]) =>
        app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: minor,
          currency: 'USD',
          localDate: day,
          category: SpendCategory.food,
          feeling: feeling,
        );
    await spend('2026-10-01', 4500, Feeling.worthIt);
    await spend('2026-10-01', 1200, Feeling.worthIt);
    await spend('2026-10-01', 1000, Feeling.notSure);
    await spend('2026-10-01', 300);
    await app.journal.addEntry(
      type: EntryType.saved,
      amountMinor: 5000,
      currency: 'USD',
      localDate: '2026-10-01',
    );
    await app.journal.markNothingDay('2026-10-02');
    await spend('2026-09-15', 2000, Feeling.notReally);
  }

  Future<({TestApp app, FakePlusStore store, PlusEntitlement? plus})> open(
    WidgetTester tester, {
    bool plusBuild = true,
    bool plusOn = true,
    double width = 360,
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = Size(width * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final store = FakePlusStore()..owns = plusOn ? const [owned] : const [];
    final plus = plusBuild
        ? PlusEntitlement(store: store, hint: MemoryPlusHint(), clock: testClock)
        : null;
    final app = TestApp(
      currency: 'USD',
      config: AppConfig(flavor: Flavor.staging, plusEnabled: plusBuild),
      plus: plus,
    );
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() => month(app));
    await app.pump(tester, location: '/timeline');
    await settle(tester, byId('tl-filter-all'));
    return (app: app, store: store, plus: plus);
  }

  Future<void> calendar(WidgetTester tester) async {
    await tester.tapId('tl-view');
    await settle(tester, byId('cal-month'));
  }

  testWidgets('without Plus on, the toggle opens the paywall, and closing '
      'it leaves the list', (tester) async {
    await open(tester, plusOn: false);
    expect(byId('tl-view'), findsOneWidget);
    await tester.tapId('tl-view');
    await settle(tester, byId('plus-screen'));
    tester.expectScreen('plus-screen');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(byId('cal-month'), findsNothing);
    expect(byId('tl-filter-all'), findsOneWidget);
  });

  testWidgets('a build without Plus: no toggle', (tester) async {
    await open(tester, plusBuild: false, plusOn: false);
    tester.expectScreen('timeline-screen');
    expect(byId('tl-view'), findsNothing);
  });

  testWidgets('the calendar: this month, Monday first, the filter and '
      'Search put away; the arrows go back to the oldest month and no '
      'further than this one; the toggle brings the list back', (
    tester,
  ) async {
    await open(tester);
    expect(tester.widget<IconButton>(
      find.descendant(of: byId('tl-view'), matching: find.byType(IconButton)),
    ).tooltip, en.tlViewCalendar);
    await calendar(tester);
    expect(textIn('cal-month', 'October 2026'), findsOneWidget);
    expect(byId('tl-filter-all'), findsNothing);
    expect(byId('tl-search'), findsNothing);
    expect(tester.widget<IconButton>(
      find.descendant(of: byId('tl-view'), matching: find.byType(IconButton)),
    ).tooltip, en.tlViewList);
    // Thursday 1 October is in the Thursday column, after Monday's.
    expect(
      tester.getTopLeft(byId('cal-day-2026-10-01')).dx,
      tester.getTopLeft(byId('cal-day-2026-10-08')).dx,
    );
    expect(
      tester.getTopLeft(byId('cal-day-2026-10-05')).dx,
      lessThan(tester.getTopLeft(byId('cal-day-2026-10-01')).dx),
    );
    expect(
      tester.getTopLeft(byId('cal-day-2026-10-05')).dy,
      greaterThan(tester.getTopLeft(byId('cal-day-2026-10-04')).dy),
      reason: 'Monday the 5th starts the next week',
    );

    IconButton arrow(String id) => tester.widget<IconButton>(
      find.descendant(of: byId(id), matching: find.byType(IconButton)),
    );
    expect(arrow('cal-next').onPressed, isNull, reason: 'this month');
    expect(arrow('cal-prev').onPressed, isNotNull);
    await tester.tapId('cal-prev');
    await tester.pumpAndSettle();
    expect(textIn('cal-month', 'September 2026'), findsOneWidget);
    expect(arrow('cal-prev').onPressed, isNull, reason: 'the oldest month');
    expect(arrow('cal-next').onPressed, isNotNull);

    await tester.tapId('tl-view');
    await tester.pumpAndSettle();
    expect(byId('cal-month'), findsNothing);
    expect(byId('tl-filter-all'), findsOneWidget);
  });

  testWidgets("each day's marks, and none on a plain day; the legend in "
      'words', (tester) async {
    await open(tester);
    await calendar(tester);
    // 1 October: noted, two feelings (worth it, not sure), side by side.
    expect(keyIn('cal-day-2026-10-01', 'cal-noted'), findsOneWidget);
    expect(keyIn('cal-day-2026-10-01', 'cal-mark-worth_it'), findsOneWidget);
    expect(keyIn('cal-day-2026-10-01', 'cal-mark-not_sure'), findsOneWidget);
    expect(keyIn('cal-day-2026-10-01', 'cal-mark-not_really'), findsNothing);
    expect(keyIn('cal-day-2026-10-01', 'cal-today'), findsNothing);
    expect(
      tester.getTopLeft(keyIn('cal-day-2026-10-01', 'cal-mark-worth_it')).dx,
      lessThan(
        tester.getTopLeft(keyIn('cal-day-2026-10-01', 'cal-mark-not_sure')).dx,
      ),
    );
    // 2 October, today: the ring, and "Nothing today" instead of the dot.
    expect(keyIn('cal-day-2026-10-02', 'cal-today'), findsOneWidget);
    expect(keyIn('cal-day-2026-10-02', 'cal-nothing'), findsOneWidget);
    expect(keyIn('cal-day-2026-10-02', 'cal-noted'), findsNothing);
    // 3 October, still to come: nothing on it, and not a button.
    for (final k in [
      'cal-noted',
      'cal-nothing',
      'cal-today',
      'cal-mark-worth_it',
      'cal-mark-not_sure',
      'cal-mark-not_really',
    ]) {
      expect(keyIn('cal-day-2026-10-03', k), findsNothing, reason: k);
    }
    for (final f in [en.feelWorth, en.feelNotSure, en.feelNotReally]) {
      expect(textIn('cal-legend', f), findsOneWidget, reason: f);
    }
  });

  testWidgets('each day reads as one: the date, then what it holds', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await calendar(tester);
    String spoken(String id) =>
        tester.getSemantics(byId(id)).getSemanticsData().label;
    expect(
      spoken('cal-day-2026-10-01'),
      'Thursday, October 1, ${en.calNoted}, ${en.calFeltWorth(2)}, '
      '${en.calFeltNotSure(1)}',
    );
    expect(
      spoken('cal-day-2026-10-02'),
      'Friday, October 2, ${en.tlToday}, '
      '${en.calMarkedNothing(en.nothingTodayButton)}',
    );
    expect(en.calMarkedNothing(en.nothingTodayButton), 'marked Nothing today');
    expect(spoken('cal-day-2026-10-03'), 'Saturday, October 3');
    await tester.tapId('cal-prev');
    await tester.pumpAndSettle();
    expect(
      spoken('cal-day-2026-09-14'),
      'Monday, September 14, ${en.calNothingNoted}',
    );
    expect(
      tester.getSemantics(byId('cal-day-2026-09-15')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    semantics.dispose();
  });

  testWidgets("a day's sheet: its entries as Timeline's rows, a day marked "
      '"Nothing today", a day with nothing noted; a day to come opens none',
      (tester) async {
    final o = await open(tester);
    await calendar(tester);
    await tester.tapId('cal-day-2026-10-01');
    await settle(tester, byId('cal-day-sheet'));
    final entries = (await tester.runAsync(o.app.journal.entries))!
        .where((e) => e.localDate == '2026-10-01');
    expect(entries, hasLength(5));
    for (final e in entries) {
      expect(byId('tl-row-${e.id}'), findsOneWidget, reason: e.id);
    }
    expect(
      find.descendant(
        of: byId('cal-day-sheet'),
        matching: find.textContaining(r'$70.00'),
      ),
      findsOneWidget,
      reason: "the day's total spent",
    );
    // A sheet has no Back button: the system back closes it.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tapId('cal-day-2026-10-02');
    await settle(tester, byId('cal-day-sheet'));
    expect(
      textIn('cal-day-sheet', en.calDayMarked(en.nothingTodayButton)),
      findsOneWidget,
    );
    expect(
      en.calDayMarked(en.nothingTodayButton),
      'You marked this day "Nothing today".',
    );
    // A sheet has no Back button: the system back closes it.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tapId('cal-prev');
    await tester.pumpAndSettle();
    await tester.tapId('cal-day-2026-09-14');
    await settle(tester, byId('cal-day-sheet'));
    expect(textIn('cal-day-sheet', en.calDayEmpty), findsOneWidget);
    expect(en.calDayEmpty, 'Nothing noted this day.');
    // A sheet has no Back button: the system back closes it.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tapId('cal-next');
    await tester.pumpAndSettle();
    await tester.tap(byId('cal-day-2026-10-03'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(byId('cal-day-sheet'), findsNothing, reason: 'a day to come');
  });

  for (final (width, least) in [(360.0, 48.0), (320.0, 40.0)]) {
    testWidgets('at ${width.round()} dp each day is at least ${least.round()} '
        'dp wide and 48 tall, its whole cell the tap target, side by side '
        'with no overlap (decision 130)', (tester) async {
      await open(tester, width: width);
      await calendar(tester);
      await tester.tapId('cal-prev');
      await tester.pumpAndSettle();
      // A full week, all past: Monday 7 to Sunday 13 September.
      final days = [
        for (var d = 7; d <= 13; d++) '2026-09-${d.toString().padLeft(2, '0')}',
      ];
      final rects = [for (final d in days) tester.getRect(byId('cal-day-$d'))];
      final column = (width - 24) / 7;
      for (final (i, r) in rects.indexed) {
        expect(r.width, greaterThanOrEqualTo(least - 0.01), reason: days[i]);
        expect(r.height, greaterThanOrEqualTo(48 - 0.01), reason: days[i]);
        expect(
          r.width,
          closeTo(column, 0.01),
          reason: '${days[i]}: the whole column is its tap target',
        );
        if (i > 0) {
          expect(
            r.left,
            greaterThanOrEqualTo(rects[i - 1].right - 0.01),
            reason: '${days[i]} starts where ${days[i - 1]} ends',
          );
        }
      }
      // A tap at a cell's very edge opens that day, not its neighbour's.
      await tester.tapAt(rects[2].centerLeft + const Offset(1, 0));
      await settle(tester, byId('cal-day-sheet'));
      expect(
        find.descendant(
          of: byId('cal-day-sheet'),
          matching: find.textContaining('Sep 9'),
        ),
        findsOneWidget,
      );
    });
  }

  testWidgets('at 320 dp and text x2 every day number stays on one line', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, width: 320);
    await calendar(tester);
    await tester.tapId('cal-prev');
    await tester.pumpAndSettle();
    for (var d = 1; d <= 30; d++) {
      final id = 'cal-day-2026-09-${d.toString().padLeft(2, '0')}';
      final number = tester.renderObject<RenderParagraph>(
        find.descendant(of: byId(id), matching: find.text('$d')),
      );
      // RenderParagraph keeps its painter private: one line means every
      // glyph box shares one top.
      final boxes = number.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: '$d'.length),
      );
      expect({for (final b in boxes) b.top}, hasLength(1), reason: id);
    }
  });

  testWidgets('Plus ending while the calendar is open: back to the list', (
    tester,
  ) async {
    final o = await open(tester);
    await calendar(tester);
    o.store.owns = const [];
    await tester.runAsync(o.plus!.refresh);
    await tester.pumpAndSettle();
    tester.expectScreen('timeline-screen');
    expect(byId('tl-filter-all'), findsOneWidget, reason: 'the list');
    expect(byId('cal-month'), findsNothing);
    expect(byId('tl-filter-all'), findsOneWidget);
  });
}
