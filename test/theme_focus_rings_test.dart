import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/theme/theme.dart';

/// The app's keyboard focus ring (keyboardFocusSide: the palette's text
/// colour, 2 dp) wherever the theme can draw it: Filled, Text and Outlined
/// buttons, icon buttons, the chips, the + button (FAB) and the switch. With
/// a keyboard or a D-pad the focused one has it; by touch none does, even
/// while it holds the focus; and it is at least 3:1 against the page and
/// against the + button's own colour, light and dark.
void main() {
  const families = ['filled', 'text', 'outlined', 'icon', 'choice', 'action', 'fab'];

  Future<void> pumpAll(
    WidgetTester tester,
    Brightness brightness,
    Map<String, FocusNode> nodes,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(brightness),
        home: Scaffold(
          floatingActionButton: FloatingActionButton(
            key: const Key('fab'),
            focusNode: nodes['fab'],
            onPressed: () {},
            child: const Icon(Icons.add),
          ),
          body: SingleChildScrollView(
            child: Column(
              children: [
                FilledButton(
                  key: const Key('filled'),
                  focusNode: nodes['filled'],
                  onPressed: () {},
                  child: const Text('Save'),
                ),
                TextButton(
                  key: const Key('text'),
                  focusNode: nodes['text'],
                  onPressed: () {},
                  child: const Text('Delete'),
                ),
                OutlinedButton(
                  key: const Key('outlined'),
                  focusNode: nodes['outlined'],
                  onPressed: () {},
                  child: const Text('Replace photo'),
                ),
                IconButton(
                  key: const Key('icon'),
                  focusNode: nodes['icon'],
                  onPressed: () {},
                  icon: const Icon(Icons.arrow_back),
                ),
                ChoiceChip(
                  key: const Key('choice'),
                  focusNode: nodes['choice'],
                  label: const Text('Worth it'),
                  selected: false,
                  onSelected: (_) {},
                ),
                ActionChip(
                  key: const Key('action'),
                  focusNode: nodes['action'],
                  label: const Text('Lunch'),
                  onPressed: () {},
                ),
                Switch(
                  key: const Key('switch'),
                  focusNode: nodes['switch'],
                  value: true,
                  onChanged: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The side the widget [family] draws its shape with.
  BorderSide? side(WidgetTester tester, String family) {
    final material = tester.widget<Material>(
      find.descendant(of: find.byKey(Key(family)), matching: find.byType(Material)).first,
    );
    final shape = material.shape;
    return shape is OutlinedBorder ? shape.side : null;
  }

  Map<String, FocusNode> nodesFor(WidgetTester tester) {
    final nodes = {for (final f in [...families, 'switch']) f: FocusNode(debugLabel: f)};
    addTearDown(() {
      for (final n in nodes.values) {
        n.dispose();
      }
    });
    final strategy = FocusManager.instance.highlightStrategy;
    addTearDown(() => FocusManager.instance.highlightStrategy = strategy);
    return nodes;
  }

  Future<void> focusAs(
    WidgetTester tester,
    FocusNode node,
    FocusHighlightStrategy strategy,
  ) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    FocusManager.instance.highlightStrategy = strategy;
    node.requestFocus();
    await tester.pumpAndSettle();
    expect(node.hasPrimaryFocus, isTrue);
  }

  for (final family in families) {
    for (final brightness in Brightness.values) {
      testWidgets('$family (${brightness.name}): the ring with a keyboard, none by touch', (
        tester,
      ) async {
        final nodes = nodesFor(tester);
        await pumpAll(tester, brightness, nodes);
        final ring = keyboardFocusSide(tester.element(find.byKey(Key(family))));
        expect(ring.width, 2);
        expect(side(tester, family), isNot(ring), reason: 'none without the focus');
        await focusAs(tester, nodes[family]!, FocusHighlightStrategy.alwaysTouch);
        expect(side(tester, family), isNot(ring), reason: 'none by touch, focus or not');
        await focusAs(tester, nodes[family]!, FocusHighlightStrategy.alwaysTraditional);
        expect(side(tester, family), ring, reason: 'the ring with a keyboard');
      });
    }
  }

  for (final brightness in Brightness.values) {
    testWidgets('the switch (${brightness.name}): its track outlined in the ring with a keyboard', (
      tester,
    ) async {
      final nodes = nodesFor(tester);
      await pumpAll(tester, brightness, nodes);
      final context = tester.element(find.byKey(const Key('switch')));
      final ring = keyboardFocusSide(context);
      final theme = Theme.of(context).switchTheme;
      const focused = {WidgetState.focused, WidgetState.selected};
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
      expect(theme.trackOutlineColor?.resolve(focused), isNot(ring.color));
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      expect(theme.trackOutlineColor?.resolve(focused), ring.color);
      expect(theme.trackOutlineWidth?.resolve(focused), ring.width);
    });

    testWidgets('the ring is at least 3:1 on the page and on the + button (${brightness.name})', (
      tester,
    ) async {
      final nodes = nodesFor(tester);
      await pumpAll(tester, brightness, nodes);
      final context = tester.element(find.byKey(const Key('fab')));
      final ring = keyboardFocusSide(context).color;
      final page = Theme.of(context).scaffoldBackgroundColor;
      final fab = tester
          .widget<Material>(
            find.descendant(of: find.byKey(const Key('fab')), matching: find.byType(Material)).first,
          )
          .color!;
      expect(contrast(ring, page), greaterThanOrEqualTo(3.0), reason: '$ring on $page');
      expect(contrast(ring, fab), greaterThanOrEqualTo(3.0), reason: '$ring on $fab');
    });
  }
}

/// WCAG's contrast ratio between two colours.
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}
