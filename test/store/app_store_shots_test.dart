// The App Store's iPhone screenshots, 6.9-inch: 1320 x 2868 pixels, which is
// 440 x 956 dp at a device pixel ratio of 3. They are the six screens of the
// Play set, in its order and on its data: the store fixtures STORE1 (STORE2
// for the goal reached), with the clock frozen at Wednesday 18 November 2026,
// 05:00 UTC, in US dollars. Each one is the app's own UI as an iPhone draws
// it, light, in English in the US, with no device frame and no status bar,
// written to build/store-shots/6.9/ as an 8-bit RGB PNG.
//
// They are pictures for the store: never baselines, and never committed. The
// tag is skipped in every other run (dart_test.yaml), so CI and the goldens
// never take them; .github/workflows/store-shots.yaml renders them with
// --run-skipped and uploads the PNGs.
@Tags(['store-shots'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/core/day_label.dart';
import 'package:piggybow/features/add/entry_sheet.dart';
import 'package:piggybow/fixtures/launch_fixture.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/money/money.dart';
import 'package:piggybow/summary/summary.dart';
import 'package:piggybow/tips/tips.dart';

import '../../tool/play_png.dart' as play_png;
import '../helpers.dart';
import '../helpers/fonts.dart';

/// Where the PNGs go, and their size in pixels.
const _dir = 'build/store-shots/6.9';
const _width = 1320;
const _height = 2868;

/// Every screenshot is taken on the iPhone ([_IPhone]).
const _iPhone = _IPhone();

void main() {
  setUpAll(loadAppFonts);

  // Each test writes its PNG first and checks the screen after, so a run
  // whose checks fail still leaves the picture of what went wrong.

  testWidgets('1 Home', (tester) async {
    _phone(tester);
    final l10n = await _english();
    await _openStore(tester, 'STORE1');
    await _shoot(tester, '1-home');

    // The pig happy for this week's save, the goal at 32 %, this week's
    // numbers with the plan bar, and the day's idea (tip 2 on 18 November).
    expect(find.text(l10n.pigHappySave), findsOneWidget);
    expect(find.text('Trip to Japan'), findsOneWidget);
    expect(
      find.text(l10n.goalCardProgress(_usd(48000), _usd(150000))),
      findsOneWidget,
    );
    // As an American reads it; the same text however the app formats it.
    expect(find.text('32%'), findsOneWidget);
    expect(find.text(l10n.weekSpent(_usd(16290))), findsOneWidget);
    expect(find.text(l10n.weekSaved(_usd(6000))), findsOneWidget);
    expect(find.text(l10n.weekPlan(_usd(25000))), findsOneWidget);
    expect(find.text(l10n.weekWorth(3)), findsOneWidget);
    expect(find.text(tipText(l10n, 2)), findsOneWidget);
  }, variant: _iPhone);

  testWidgets('2 The Add sheet, filled', (tester) async {
    _phone(tester);
    final l10n = await _english();
    await _openStore(tester, 'STORE1');
    // Add opens on Spent: the amount, the category, the feeling, the note,
    // in the order a person fills them in.
    await _press(tester, 'home-add');
    await _waitFor(tester, byId('add-amount'));
    await tester.enterId('add-amount', '18.50');
    await _reveal(tester, 'add-cat-food');
    await _press(tester, 'add-cat-food');
    await _reveal(tester, 'add-feel-worth');
    await _press(tester, 'add-feel-worth');
    await _reveal(tester, 'add-note');
    await tester.enterId('add-note', 'Dinner with friends');
    // The keyboard down, as its Done key leaves it: no field is focused, so
    // no caret is drawn. A widget test never draws a keyboard, and its
    // insets stay at zero, so the sheet is laid out as with it down.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    // The sheet from its top, scrolled only as far as "Today" needs, so the
    // amount and Today show together.
    final sheet = find
        .descendant(
          of: find.byType(EntrySheet),
          matching: find.byType(Scrollable),
        )
        .first;
    tester.state<ScrollableState>(sheet).position.jumpTo(0);
    await tester.pumpAndSettle();
    await _reveal(tester, 'add-date');
    await _shoot(tester, '2-add');

    expect(tester.testTextInput.isVisible, isFalse, reason: 'keyboard down');
    expect(find.text('18.50'), findsOneWidget);
    expect(find.text(l10n.addAmountPreview(_usd(1850))), findsOneWidget);
    expect(
      tester.getSemantics(byId('add-cat-food')),
      isSemantics(isSelected: true),
    );
    expect(
      tester
          .widget<ChoiceChip>(
            find.descendant(
              of: byId('add-feel-worth'),
              matching: find.byType(ChoiceChip),
            ),
          )
          .selected,
      isTrue,
    );
    expect(find.text('Dinner with friends'), findsOneWidget);
    expect(find.text(l10n.addDateToday), findsOneWidget);
  }, variant: _iPhone);

  testWidgets('3 Summary, this week', (tester) async {
    _phone(tester);
    final l10n = await _english();
    await _openStore(tester, 'STORE1');
    await _press(tester, 'tab-summary');
    await _waitFor(tester, byId('sum-by-category'));
    // Week is where Summary opens; tapped all the same, as a person would.
    await _press(tester, 'sum-week');
    await _shoot(tester, '3-summary');

    // Monday 16 to Sunday 22 November, its totals, the five categories and
    // how the spends felt; the current week, so Next can't be tapped.
    final week = periodContaining(PeriodKind.week, '2026-11-18');
    expect(find.text(periodLabel(week, '2026-11-18', 'en_US')), findsOneWidget);
    expect(find.text(_usd(16290)), findsOneWidget);
    expect(byId('sum-plan-bar'), findsOneWidget);
    for (final id in ['groceries', 'home', 'fun', 'food', 'transport']) {
      expect(byId('sum-cat-$id'), findsOneWidget, reason: id);
    }
    expect(find.text(l10n.sumWorthLine(3, 1, 1)), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.descendant(
              of: byId('sum-next'),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNull,
    );
  }, variant: _iPhone);

  testWidgets('4 A goal reached: the celebration', (tester) async {
    _phone(tester);
    final l10n = await _english();
    // The goal at $1,450.00: the person's own $50.00 save reaches it, and
    // Home shows the celebration once, as on the phone.
    await _openStore(tester, 'STORE2');
    await _press(tester, 'goal-card');
    await _waitFor(tester, byId('goal-add-savings'));
    await _press(tester, 'goal-add-savings');
    await _waitFor(tester, byId('add-amount'));
    await tester.enterId('add-amount', '50');
    await _press(tester, 'add-submit');
    await _waitFor(tester, find.text(l10n.goalDoneTitle));
    await _shoot(tester, '4-goal-reached');

    expect(byId('goal-done-screen'), findsOneWidget);
    expect(find.text(l10n.goalDoneTitle), findsOneWidget);
    expect(
      find.text(l10n.goalDoneBody('Trip to Japan', _usd(150000))),
      findsOneWidget,
    );
  }, variant: _iPhone);

  testWidgets('5 Timeline, all days', (tester) async {
    _phone(tester);
    final l10n = await _english();
    await _openStore(tester, 'STORE1');
    await _press(tester, 'tab-timeline');
    await _waitFor(tester, byId('tl-filter-all'));
    // All is where Timeline opens; tapped all the same, as a person would.
    await _press(tester, 'tl-filter-all');
    await _shoot(tester, '5-timeline');

    // Today, Yesterday and Monday, each with its totals; Tuesday's save in
    // the accent with its plus sign.
    expect(find.text(l10n.tlToday), findsOneWidget);
    expect(find.text(l10n.tlYesterday), findsOneWidget);
    final monday = dayLabel(
      l10n,
      'en_US',
      DateTime(2026, 11, 16),
      today: DateTime(2026, 11, 18),
    );
    expect(find.text(monday), findsOneWidget);
    expect(find.text('+${_usd(6000)}'), findsOneWidget);
  }, variant: _iPhone);

  testWidgets('6 Welcome, the first screen', (tester) async {
    _phone(tester);
    final l10n = await _english();
    // A new install: no fixture, a blank journal, onboarding not done. The
    // currency is the phone's, US dollars.
    final app = _app(Clock(fixed: storeNow), onboarded: false);
    await tester.runAsync(app.openJournal);
    await app.pump(tester);
    await _waitFor(tester, byId('onb-currency'));
    await _shoot(tester, '6-welcome');

    expect(byId('onb-welcome'), findsOneWidget);
    expect(find.text(l10n.onbWelcomeTitle), findsOneWidget);
    expect(find.text(l10n.onbWelcomePrivacy), findsOneWidget);
    expect(
      find.text(l10n.onbCurrencyLine(l10n.currencyName('USD'), r'$')),
      findsOneWidget,
    );
    // Restoring a backup file is Android's alone: the iPhone never offers it.
    expect(byId('onb-restore'), findsNothing);
  }, variant: _iPhone);
}

/// The iPhone, for each test. The iOS platform, so the app makes its iPhone
/// choices: centred titles, iOS scrolling and text fields, and no backup
/// restore on Welcome. Real shadows: widget tests otherwise draw a solid
/// outline in place of each one, which no phone shows. A steady caret: on
/// iOS it fades in and out for as long as a field is focused, and the app
/// would never settle. No keyboard focus highlight, which no finger leaves.
///
/// A variant rather than a tearDown: flutter_test checks that the platform
/// and the shadows are back to their defaults as soon as the test body ends,
/// before any tearDown runs, and a variant puts them back inside the body.
class _IPhone extends TestVariant<TargetPlatform> {
  const _IPhone();

  @override
  Iterable<TargetPlatform> get values => const [TargetPlatform.iOS];

  @override
  String describeValue(TargetPlatform value) => 'iPhone';

  @override
  Future<_Saved> setUp(TargetPlatform value) async {
    final saved = (
      platform: debugDefaultTargetPlatformOverride,
      shadowsOff: debugDisableShadows,
      steadyCaret: EditableText.debugDeterministicCursor,
      highlight: FocusManager.instance.highlightStrategy,
    );
    debugDefaultTargetPlatformOverride = value;
    debugDisableShadows = false;
    EditableText.debugDeterministicCursor = true;
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTouch;
    return saved;
  }

  @override
  Future<void> tearDown(TargetPlatform value, _Saved memento) async {
    debugDefaultTargetPlatformOverride = memento.platform;
    debugDisableShadows = memento.shadowsOff;
    EditableText.debugDeterministicCursor = memento.steadyCaret;
    FocusManager.instance.highlightStrategy = memento.highlight;
  }
}

/// What [_IPhone] changes, as it was before the test.
typedef _Saved = ({
  TargetPlatform? platform,
  bool shadowsOff,
  bool steadyCaret,
  FocusHighlightStrategy highlight,
});

/// The 6.9-inch iPhone's screen at 3 pixels per dp, with no inset for a
/// status bar or a home indicator: the store shows no device frame, and the
/// whole height goes to the app.
void _phone(WidgetTester tester) {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = Size(_width.toDouble(), _height.toDouble());
  addTearDown(tester.view.reset);
}

/// The app's English strings, for the checks.
Future<AppLocalizations> _english() =>
    AppLocalizations.delegate.load(const Locale('en'));

/// An amount as the app shows it in the US.
String _usd(int minor) => formatMoney(minor, 'USD', 'en_US');

/// The app as a new iPhone in the US has it, on [clock]: English, US
/// dollars, the light appearance, and what a store build offers (no backup
/// file yet, no Plus, no pig tips).
TestApp _app(Clock clock, {bool onboarded = true}) => TestApp(
  deviceCountry: 'US',
  deviceLocaleName: 'en_US',
  currency: 'USD',
  onboarded: onboarded,
  clock: clock,
  config: const AppConfig(flavor: Flavor.prod, backupFileEnabled: false),
)..prefs.appearance = 'light';

/// Home on the store fixture [id] (STORE1 or STORE2), written as a launch
/// with that fixture writes it: only on its own day, only into a blank
/// journal, with the app's clock frozen at its now.
Future<void> _openStore(WidgetTester tester, String id) async {
  // A store fixture never reads the mood contract's cases.
  final fixture = LaunchFixture.byId(id, '{"cases": []}');
  expect(fixture.error, isNull, reason: id);
  final app = _app(fixture.clock);
  await tester.runAsync(app.openJournal);
  expect(fixture.check(app.localDay.todayWire), isNull, reason: id);
  expect(
    await tester.runAsync(() => fixture.write(app.journal)),
    isNull,
    reason: id,
  );
  await app.pump(tester);
  await _waitFor(tester, byId('home-pig-line'));
}

/// Pumps until [finder] finds something (the journal answers over a few
/// frames), then lets every animation finish.
Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 40 && finder.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pumpAndSettle();
}

/// Taps [id] where it shows, as a finger would, then lets the app settle. A
/// control that isn't on screen fails here, by its id.
Future<void> _press(WidgetTester tester, String id) async {
  expect(byId(id).hitTestable(), findsOneWidget, reason: '$id on screen');
  await tester.tap(byId(id));
  await tester.pumpAndSettle();
}

/// Scrolls the least that shows [id] whole, and not at all when it already
/// shows, so what is above it stays on screen as long as it can.
Future<void> _reveal(WidgetTester tester, String id) async {
  await Scrollable.ensureVisible(
    tester.element(byId(id)),
    alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
  );
  await tester.pumpAndSettle();
}

/// The whole screen, written to build/store-shots/6.9/[name].png.
///
/// The image is the root of the render tree, the view itself, so a sheet or
/// a route over the tabs is in it, at the view's physical size. It is laid
/// over the page's own colour, so nothing in it can be see-through: the App
/// Store refuses transparent pixels. tool/play_png.dart then checks that
/// every pixel is opaque and writes it as an 8-bit RGB PNG with no alpha
/// channel and no metadata, and the file is checked again as written.
Future<void> _shoot(WidgetTester tester, String name) async {
  await tester.pumpAndSettle();
  var root = tester.renderObject(find.byType(MaterialApp));
  while (root.parent != null) {
    root = root.parent!;
  }
  expect(root, isA<RenderView>(), reason: 'the root of the render tree');
  expect(root.debugNeedsPaint, isFalse, reason: 'the frame is painted');
  final bounds = root.paintBounds;
  expect(
    bounds.size,
    Size(_width.toDouble(), _height.toDouble()),
    reason: '$name: the view in pixels',
  );
  final layer = root.debugLayer! as OffsetLayer;
  final page = Theme.of(
    tester.element(find.byType(Scaffold).first),
  ).scaffoldBackgroundColor;
  // Rasterising and encoding happen outside the test's fake clock.
  final encoded = await tester.runAsync(() async {
    final frame = await layer.toImage(bounds);
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawColor(page, BlendMode.src)
      ..drawImage(frame, Offset.zero, Paint());
    final picture = recorder.endRecording();
    final flat = await picture.toImage(frame.width, frame.height);
    final png = await flat.toByteData(format: ui.ImageByteFormat.png);
    picture.dispose();
    frame.dispose();
    flat.dispose();
    return png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
  });
  final rgb = play_png.toRgb(encoded!);
  final file = File('$_dir/$name.png')..createSync(recursive: true);
  file.writeAsBytesSync(rgb, flush: true);
  expect(
    play_png.check(file.readAsBytesSync(), width: _width, height: _height),
    isNull,
    reason: file.path,
  );
  debugPrint(
    '${file.path}: ${_width}x$_height, 8-bit RGB, ${rgb.length} bytes',
  );
}
