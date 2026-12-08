import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/focus_ring.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/theme/palettes.dart';
import 'package:piggybow/theme/theme.dart';

import 'helpers.dart';

/// The keyboard focus ring on rows (FocusRing): Timeline's rows, Me's rows
/// and Me's switches, and every ListTile in the app. With a keyboard or a
/// D-pad, the focused row has the app's ring (the palette's text colour,
/// 2 dp), at least 3:1 against every surface a row sits on, in every
/// palette, light and dark. By touch, none, even while the row holds the
/// focus.
void main() {
  Future<TestApp> open(WidgetTester tester, String location) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final app = TestApp(currency: 'USD');
    await tester.runAsync(app.openJournal);
    await tester.runAsync(
      () => app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 1250,
        currency: 'USD',
        localDate: '2026-10-01',
        category: SpendCategory.food,
        feeling: Feeling.worthIt,
        note: 'Lunch with Mai',
      ),
    );
    await app.pump(tester, location: location);
    await tester.pumpAndSettle();
    return app;
  }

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

  /// How many rows on screen show a ring.
  int ringsShown(WidgetTester tester) => tester
      .widgetList<DecoratedBox>(
        find.descendant(
          of: find.byType(FocusRing),
          matching: find.byType(DecoratedBox),
        ),
      )
      .where((b) => b.position == DecorationPosition.foreground && b.decoration is ShapeDecoration)
      .length;

  /// The row's own focus (its InkWell's, which its FocusRing gives it).
  FocusNode rowFocus(WidgetTester tester, String id) => Focus.of(
    tester.element(find.descendant(of: byId(id), matching: find.byType(Text)).first),
  );

  /// A touch somewhere harmless: Flutter then shows focus as for touch.
  Future<void> touch(WidgetTester tester) async {
    final gesture = await tester.createGesture(kind: PointerDeviceKind.touch);
    await gesture.down(const Offset(1, 1));
    await gesture.up();
    await tester.pump();
  }

  for (final (surface, location, id) in [
    ('Timeline, a row', '/timeline', 'tl-row-entry-1'),
    ("Me, a row (Home currency)", '/me', 'me-currency'),
    ("Me, a switch (the pig's letters)", '/me', 'me-letters'),
  ]) {
    testWidgets('$surface: with a key, the focused row has the ring; after a '
        'touch, none, though it keeps the focus', (tester) async {
      await open(tester, location);
      await tester.revealId(id);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(FocusManager.instance.highlightMode, FocusHighlightMode.traditional);
      final node = rowFocus(tester, id)..requestFocus();
      await tester.pumpAndSettle();
      expect(node.hasPrimaryFocus, isTrue);
      expect(ring(tester, id), keyboardFocusSide(tester.element(byId(id))));
      expect(ringsShown(tester), 1, reason: 'the focused row only');

      await touch(tester);
      expect(FocusManager.instance.highlightMode, FocusHighlightMode.touch);
      expect(node.hasPrimaryFocus, isTrue);
      expect(ring(tester, id), isNull);
      expect(ringsShown(tester), 0);
    });
  }

  group('FocusRing', () {
    Future<void> row(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: Column(
              children: [
                FocusRing(
                  builder: (_, focus) => ListTile(
                    focusNode: focus,
                    title: const Text('Row'),
                    onTap: () {},
                    trailing: IconButton(
                      onPressed: () {},
                      icon: const Icon(Icons.add),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }

    BorderSide? rowRing(WidgetTester tester) {
      final d = tester
          .widget<DecoratedBox>(
            find.descendant(of: find.byType(FocusRing), matching: find.byType(DecoratedBox)).first,
          )
          .decoration;
      return d is ShapeDecoration ? (d.shape as OutlinedBorder).side : null;
    }

    testWidgets("rings the row's own focus only: not while its own button "
        'has it', (tester) async {
      await row(tester);
      Focus.of(tester.element(find.text('Row'))).requestFocus();
      await tester.pump();
      expect(rowRing(tester), isNotNull);
      Focus.of(tester.element(find.byIcon(Icons.add))).requestFocus();
      await tester.pump();
      expect(rowRing(tester), isNull, reason: 'the button has a ring of its own');
    });

    testWidgets('paint only: the row is the same size with the ring', (tester) async {
      await row(tester);
      Focus.of(tester.element(find.text('Row'))).requestFocus();
      await tester.pump();
      expect(rowRing(tester), isNotNull);
      final ringed = tester.getRect(find.byType(ListTile));
      // A touch: the row keeps the focus, without the ring.
      await touch(tester);
      expect(rowRing(tester), isNull);
      expect(tester.getRect(find.byType(ListTile)), ringed);
    });

    testWidgets("clear of the screen's edges: 4 dp in from the row's sides, "
        'along its top and bottom, its corners rounded', (tester) async {
      await row(tester);
      Focus.of(tester.element(find.text('Row'))).requestFocus();
      await tester.pump();
      expect(rowRing(tester), isNotNull);
      final shape = (tester
                  .widget<DecoratedBox>(
                    find.descendant(of: find.byType(FocusRing), matching: find.byType(DecoratedBox)).first,
                  )
                  .decoration
              as ShapeDecoration)
          .shape;
      final size = tester.getSize(find.byType(FocusRing));
      final path = shape.getOuterPath(Offset.zero & size);
      final drawn = path.getBounds();
      expect(drawn.left, greaterThanOrEqualTo(4));
      expect(size.width - drawn.right, greaterThanOrEqualTo(4));
      expect(drawn.top, 0);
      expect(drawn.bottom, size.height);
      // Rounded: the corner of the rectangle it runs along is outside it.
      expect(path.contains(drawn.center), isTrue);
      expect(path.contains(drawn.topLeft + const Offset(0.5, 0.5)), isFalse);
      expect(path.contains(drawn.bottomRight - const Offset(0.5, 0.5)), isFalse);
    });
  });

  test('the ring is at least 3:1 on every surface a row sits on, in every '
      'palette, light and dark', () {
    for (final plus in [null, ...PlusPalette.values]) {
      for (final brightness in Brightness.values) {
        final theme = buildTheme(brightness, plusPalette: plus);
        final ringColour = theme.extension<PiggybowPalette>()!.text;
        final s = theme.colorScheme;
        final surfaces = <String, Color?>{
          'page': theme.scaffoldBackgroundColor,
          'surface': s.surface,
          'surfaceContainerLowest': s.surfaceContainerLowest,
          'surfaceContainerLow': s.surfaceContainerLow,
          'surfaceContainer': s.surfaceContainer,
          'surfaceContainerHigh': s.surfaceContainerHigh,
          'surfaceContainerHighest': s.surfaceContainerHighest,
          'sheet': theme.bottomSheetTheme.backgroundColor,
          'dialog': theme.dialogTheme.backgroundColor,
          'card': theme.cardTheme.color,
        };
        for (final MapEntry(key: name, value: colour) in surfaces.entries) {
          if (colour == null) continue;
          expect(
            contrast(ringColour, colour),
            greaterThanOrEqualTo(3.0),
            reason: '${plus?.name ?? 'default'} $brightness: $name',
          );
        }
      }
    }
  });

  test('every ListTile in the app, and each Timeline row, takes its focus '
      'from a FocusRing', () {
    final tile = RegExp(r'\b(?:Switch|Checkbox|Radio)?ListTile\(');
    final ringed = RegExp(
      r'FocusRing\(builder: \(_, focus\) => (?:Switch|Checkbox|Radio)?ListTile\(\n\s*focusNode: focus,\n',
    );
    var tiles = 0;
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll(r'\', '/');
      if (!path.endsWith('.dart') || path.contains('lib/l10n/gen/')) continue;
      final code = f
          .readAsStringSync()
          .replaceAll('\r\n', '\n')
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      final all = tile.allMatches(code).length;
      expect(ringed.allMatches(code).length, all, reason: path);
      tiles += all;
    }
    expect(tiles, greaterThanOrEqualTo(24), reason: 'the tiles were found');
    final timeline = File('lib/features/timeline/timeline_screen.dart').readAsStringSync();
    expect(
      timeline.replaceAll('\r\n', '\n'),
      contains(
        "'tl-row-\${e.id}',\n"
        '      button: true,\n'
        '      child: FocusRing(builder: (_, focus) => InkWell(\n'
        '        focusNode: focus,\n',
      ),
    );
  });
}

/// WCAG's contrast ratio between two colours.
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}
