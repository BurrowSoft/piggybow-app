import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/theme/theme.dart';

import 'helpers.dart';

/// A popup menu's items (the edit sheet's Add again today, the goal's Edit
/// and End): with a keyboard or a D-pad, the focused item has the app's
/// focus ring (the palette's text colour, 2 dp), at least 3:1 against the
/// menu, light and dark. Used by touch, no ring, even while an item holds
/// the focus.
void main() {
  Future<void> openMenu(WidgetTester tester, {String appearance = 'light'}) async {
    final app = TestApp(currency: 'USD')..prefs.appearance = appearance;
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
    await app.pump(tester);
    await tester.tapId('tab-timeline');
    await tester.pumpAndSettle();
    await tester.tapId('tl-row-entry-1');
    await tester.tapId('edit-more');
  }

  Finder item() => find.byWidgetPredicate((w) => w is PopupMenuItem<String>);

  /// The item's own focus (its InkWell's).
  FocusNode itemFocus(WidgetTester tester) =>
      Focus.of(tester.element(find.descendant(of: item(), matching: find.byType(Text))));

  /// The side of a ring drawn over the item, or null when none is.
  BorderSide? ring(WidgetTester tester) {
    for (final box in tester.widgetList<DecoratedBox>(
      find.descendant(of: item(), matching: find.byType(DecoratedBox)),
    )) {
      final d = box.decoration;
      if (box.position == DecorationPosition.foreground &&
          d is ShapeDecoration &&
          d.shape is OutlinedBorder &&
          (d.shape as OutlinedBorder).side != BorderSide.none) {
        return (d.shape as OutlinedBorder).side;
      }
    }
    return null;
  }

  testWidgets('by touch: no ring, even while the item has the focus', (tester) async {
    await openMenu(tester);
    expect(FocusManager.instance.highlightMode, FocusHighlightMode.touch);
    final node = itemFocus(tester)..requestFocus();
    await tester.pump();
    expect(node.hasPrimaryFocus, isTrue);
    expect(ring(tester), isNull);
  });

  testWidgets('with a keyboard: the focused item has the ring', (tester) async {
    await openMenu(tester);
    expect(ring(tester), isNull, reason: 'none before a key');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(FocusManager.instance.highlightMode, FocusHighlightMode.traditional);
    expect(itemFocus(tester).hasPrimaryFocus, isTrue);
    expect(ring(tester), keyboardFocusSide(tester.element(item())));
  });

  for (final appearance in ['light', 'dark']) {
    testWidgets('the ring is at least 3:1 against the menu ($appearance)', (tester) async {
      await openMenu(tester, appearance: appearance);
      final context = tester.element(item());
      expect(
        Theme.of(context).brightness,
        appearance == 'dark' ? Brightness.dark : Brightness.light,
      );
      final menu = tester.widget<Material>(
        find.ancestor(of: item(), matching: find.byType(Material)).first,
      );
      final surface = ElevationOverlay.applySurfaceTint(
        menu.color!,
        menu.surfaceTintColor,
        menu.elevation,
      );
      final side = keyboardFocusSide(context);
      expect(side.width, 2);
      expect(contrast(side.color, surface), greaterThanOrEqualTo(3.0), reason: '${side.color} on $surface');
    });
  }

  test('every popup menu item in the app is an appMenuItem, with the ring', () {
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll(r'\', '/');
      if (!path.endsWith('.dart') || path == 'lib/core/menu_item.dart') continue;
      expect(f.readAsStringSync(), isNot(contains(RegExp(r'PopupMenuItem\s*[(<]'))), reason: path);
    }
  });
}

/// WCAG's contrast ratio between two colours.
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}
