import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/core/focus_ring.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/theme/theme.dart';

import 'app_lock_test.dart' show FakeBiometrics;
import 'helpers.dart';

/// F3, the focus families after #217's rows: a category tile (the Add
/// sheet), a goal card (Home), a key of the lock's keypad, a segment of the
/// pill (Summary's period) and a tab. With a key, the focused one has the
/// app's ring; after a touch, none, though it keeps the focus; the ring is
/// paint only. And the segmented buttons (the Add sheet's Spent/Saved,
/// Timeline's filter) take the ring from the theme, as the chips do.
void main() {
  /// The ring [id]'s FocusRing draws, or null when it draws none.
  BorderSide? ring(WidgetTester tester, String id) {
    final box = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.descendant(of: byId(id), matching: find.byType(FocusRing)),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(box.position, DecorationPosition.foreground);
    final d = box.decoration;
    return d is ShapeDecoration ? (d.shape as OutlinedBorder).side : null;
  }

  /// The control's own focus (its InkWell's, which its FocusRing gives it).
  FocusNode ownFocus(WidgetTester tester, String id) => Focus.of(
    tester.element(find.descendant(of: byId(id), matching: find.byType(Text)).first),
  );

  /// A touch that does nothing: a finger down, then cancelled, so it's no
  /// tap (at the screen's corner a tap would close the Add sheet, its
  /// barrier being there). Flutter then shows focus as for touch.
  Future<void> touch(WidgetTester tester) async {
    final gesture = await tester.createGesture(kind: PointerDeviceKind.touch);
    await gesture.down(const Offset(1, 1));
    await gesture.cancel();
    await tester.pump();
  }

  void phone(WidgetTester tester) {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
  }

  Future<void> addSheet(WidgetTester tester) async {
    phone(tester);
    final app = TestApp();
    await tester.runAsync(app.openJournal);
    await app.pump(tester);
    await tester.pumpAndSettle();
    await tester.tapId('home-add');
    await tester.pumpAndSettle();
  }

  Future<void> homeWithAGoal(WidgetTester tester) async {
    phone(tester);
    final app = TestApp();
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() async {
      final t = DateTime.utc(2026, 9);
      await app.journal.putGoal(
        Goal(
          id: 'g1',
          name: 'Bike',
          targetMinor: 100000,
          createdAt: t,
          updatedAt: t,
          status: GoalStatus.active,
        ),
      );
    });
    await app.pump(tester);
    await tester.pumpAndSettle();
  }

  Future<void> locked(WidgetTester tester) async {
    phone(tester);
    final lock = AppLock(
      store: MemorySecretStore(),
      biometrics: FakeBiometrics()..has = false,
      firstRun: MemoryFirstRunMarker(),
      iterations: 50,
    );
    await tester.runAsync(() => lock.setPin('2468'));
    lock.lockNow();
    final app = TestApp(appLock: lock);
    await tester.runAsync(app.openJournal);
    await app.pump(tester);
    for (var i = 0; i < 100 && byId('lock-screen').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    tester.expectScreen('lock-screen');
  }

  Future<void> at(WidgetTester tester, String location) async {
    phone(tester);
    final app = TestApp();
    await tester.runAsync(app.openJournal);
    await app.pump(tester, location: location);
    await tester.pumpAndSettle();
  }

  for (final (family, open, id) in <(String, Future<void> Function(WidgetTester), String)>[
    ('the Add sheet, a category tile', addSheet, 'add-cat-food'),
    ('Home, a goal card', homeWithAGoal, 'goal-card'),
    ("the lock's keypad, a key", locked, 'pin-key-1'),
    ('the pill (Summary), the selected segment', (t) => at(t, '/summary'), 'sum-week'),
    ('the pill (Summary), a segment', (t) => at(t, '/summary'), 'sum-month'),
    ('the tab bar, the selected tab', (t) => at(t, '/'), 'tab-home'),
    ('the tab bar, a tab', (t) => at(t, '/'), 'tab-timeline'),
  ]) {
    testWidgets('$family: with a key, the ring; after a touch, none, though it '
        'keeps the focus; paint only', (tester) async {
      await open(tester);
      await tester.revealId(id);
      expect(byId(id), findsOneWidget);
      expect(
        find.descendant(of: byId(id), matching: find.byType(FocusRing)),
        findsOneWidget,
        reason: 'its own FocusRing',
      );
      final before = tester.getRect(byId(id));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(FocusManager.instance.highlightMode, FocusHighlightMode.traditional);
      final node = ownFocus(tester, id)..requestFocus();
      await tester.pumpAndSettle();
      expect(node.hasPrimaryFocus, isTrue);
      final side = ring(tester, id);
      expect(side, isNotNull, reason: 'the ring with a key');
      expect(side!.width, 2);
      expect(tester.getRect(byId(id)), before, reason: 'paint only');

      await touch(tester);
      expect(FocusManager.instance.highlightMode, FocusHighlightMode.touch);
      expect(node.hasPrimaryFocus, isTrue);
      expect(ring(tester, id), isNull);
    });
  }

  /// The colours [control] paints with (each Paint's, as 8-bit ARGB: a Paint
  /// keeps its colour in single precision, so it can differ from the theme's
  /// in the last bits), recorded from its render object down.
  Set<int> painted(WidgetTester tester, Finder control) {
    final canvas = TestRecordingCanvas();
    tester.renderObject(control).paint(TestRecordingPaintingContext(canvas), Offset.zero);
    return {
      for (final call in canvas.invocations)
        for (final a in call.invocation.positionalArguments)
          if (a is Paint) a.color.toARGB32(),
    };
  }

  String hex(int argb) => '0x${argb.toRadixString(16).padLeft(8, '0')}';

  // KR-6t: a theme ring (the segmented buttons, TextButton, the + button)
  // goes when focus stops being shown, though the control keeps the focus:
  // the touch changes none of its states, so the app's theme rebuilds it.
  for (final (what, open, id, control) in <(
    String,
    Future<void> Function(WidgetTester),
    String,
    Finder Function(),
  )>[
    (
      "the Add sheet's Spent/Saved",
      addSheet,
      'add-seg-saved',
      () => find.ancestor(
        of: byId('add-seg-saved'),
        matching: find.byWidgetPredicate((w) => w is SegmentedButton),
      ),
    ),
    (
      "the lock's Forgot (a TextButton)",
      locked,
      'lock-forgot',
      () => find.descendant(of: byId('lock-forgot'), matching: find.byType(TextButton)),
    ),
    (
      "a dialog's TextButton (the lock's Forgot PIN → Cancel)",
      (t) async {
        await locked(t);
        await t.tapId('lock-forgot');
        await t.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
      },
      'lock-forgot-cancel',
      () => find.descendant(
        of: byId('lock-forgot-cancel'),
        matching: find.byType(TextButton),
      ),
    ),
    (
      "Home's + Add (the + button)",
      (t) => at(t, '/'),
      'home-add',
      () => find.descendant(
        of: byId('home-add'),
        matching: find.byType(FloatingActionButton),
      ),
    ),
  ]) {
    testWidgets('$what: the theme ring with a key; after a touch, none, though '
        'it keeps the focus (KR-6t)', (tester) async {
      await open(tester);
      await tester.revealId(id);
      expect(byId(id), findsOneWidget);
      expect(control(), findsOneWidget);
      final ring = keyboardFocusSide(tester.element(byId(id)));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(FocusManager.instance.highlightMode, FocusHighlightMode.traditional);
      final node = ownFocus(tester, id)..requestFocus();
      await tester.pumpAndSettle();
      expect(node.hasPrimaryFocus, isTrue);
      final argb = ring.color.toARGB32();
      final withKey = painted(tester, control());
      expect(
        withKey,
        contains(argb),
        reason: 'the ring with a key: ring ${hex(argb)}, painted '
            '${withKey.map(hex).join(', ')}',
      );

      await touch(tester);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.highlightMode, FocusHighlightMode.touch);
      expect(node.hasPrimaryFocus, isTrue);
      final touched = painted(tester, control());
      expect(
        touched,
        isNot(contains(argb)),
        reason: 'none after a touch: ring ${hex(argb)}, painted '
            '${touched.map(hex).join(', ')}',
      );
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('the segmented buttons (${brightness.name}): the ring from the '
        'theme with a key, Material\'s outline otherwise', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(brightness),
          home: Scaffold(
            body: SegmentedButton<int>(
              key: const Key('segmented'),
              segments: const [
                ButtonSegment(value: 1, label: Text('Spent')),
                ButtonSegment(value: 2, label: Text('Saved')),
              ],
              selected: const {1},
              onSelectionChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byKey(const Key('segmented')));
      expect(find.byKey(const Key('segmented')), findsOneWidget);
      final ring = keyboardFocusSide(context);
      final theme = Theme.of(context);
      final side = theme.segmentedButtonTheme.style?.side;
      expect(side, isNotNull, reason: 'the theme sets the side');
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic,
      );
      for (final states in [
        {WidgetState.focused},
        {WidgetState.focused, WidgetState.selected},
      ]) {
        expect(side!.resolve(states), ring, reason: '$states, with a key');
      }
      expect(side!.resolve({})?.color, theme.colorScheme.outline);
      // The ring wraps the whole button, so the focused segment's own cue:
      // a fill of the text colour at 12%, with a key (option b).
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      final overlay = theme.segmentedButtonTheme.style?.overlayColor;
      expect(overlay, isNotNull, reason: 'the theme sets the overlay');
      final cue = ring.color.withValues(alpha: 0.12);
      expect(overlay!.resolve({WidgetState.focused}), cue);
      expect(overlay.resolve({WidgetState.focused, WidgetState.selected}), cue);
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
      expect(side.resolve({WidgetState.focused}), isNot(ring), reason: 'by touch');
      expect(side.resolve({WidgetState.focused})?.color, theme.colorScheme.outline);
      // By touch, Material 3's own overlays, unchanged: Flutter's own
      // arithmetic for them (its defaults use withOpacity).
      final s = theme.colorScheme;
      expect(
        overlay.resolve({WidgetState.focused}),
        // ignore: deprecated_member_use
        s.onSurface.withOpacity(0.1),
      );
      expect(
        overlay.resolve({WidgetState.pressed, WidgetState.selected}),
        // ignore: deprecated_member_use
        s.onSecondaryContainer.withOpacity(0.1),
      );
      expect(
        overlay.resolve({WidgetState.hovered}),
        // ignore: deprecated_member_use
        s.onSurface.withOpacity(0.08),
      );
      expect(overlay.resolve({}), isNull);
    });
  }
}
