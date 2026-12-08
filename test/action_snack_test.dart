import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/action_snack.dart';
import 'package:piggybow/core/device.dart';
import 'package:piggybow/core/semantics_id.dart';
import 'package:piggybow/core/snack_message.dart';
import 'package:piggybow/theme/palettes.dart';
import 'package:piggybow/theme/theme.dart';

import 'helpers.dart';

/// A message with a button that goes by itself (Undo, the round-up offer):
/// one rule for all of them (decision 142, F-UNDO-1, WCAG 2.2.1). By touch,
/// it goes after 8 s, or the longer time Android's "Time to take action"
/// asks for. After a key (a keyboard, a D-pad), it stays, with the focus on
/// its button: Enter uses it, Escape closes it, and Tab out of it closes it
/// too; focus then goes back where the action says. A screen reader keeps it
/// up and the focus where it was, as before.
void main() {
  /// A screen with three rows and a Show button whose message's focus goes to
  /// row-b after its button, else to the first of gone (never on screen)
  /// and row-c.
  Future<List<int>> show(WidgetTester tester, {bool keys = false}) async {
    final calls = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                for (final id in ['row-a', 'row-b', 'row-c'])
                  TestId(
                    id,
                    button: true,
                    child: TextButton(onPressed: () {}, child: Text(id)),
                  ),
                TestId(
                  'show',
                  button: true,
                  child: TextButton(
                    onPressed: () => showActionSnack(
                      ScaffoldMessenger.of(context),
                      lines: const ['Removed.'],
                      action: 'Undo',
                      onAction: () => calls.add(1),
                      focusAfter: const ActionSnackFocus(
                        used: ['row-b'],
                        otherwise: ['gone', 'row-c'],
                      ),
                    ),
                    child: const Text('Show'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (keys) {
      await tester.pressId('show');
    } else {
      await tester.tapId('show');
      await tester.pumpAndSettle();
    }
    return calls;
  }

  Finder undo() =>
      find.ancestor(of: find.text('Undo'), matching: find.byType(TextButton));

  group('by touch', () {
    testWidgets('it goes after 8 s, with no focus moved', (tester) async {
      await show(tester);
      expect(find.text('Removed.'), findsOneWidget);
      expect(tester.focusIn(undo()), isFalse);
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsOneWidget, reason: 'still at 7 s');
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pumpAndSettle();
      expect(find.text('Removed.'), findsNothing);
    });

    group("Android's \"Time to take action\"", () {
      const channel = MethodChannel(settingsChannel);

      void answer(WidgetTester tester, Future<Object?> Function(MethodCall) f) {
        final messenger = tester.binding.defaultBinaryMessenger;
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        messenger.setMockMethodCallHandler(channel, f);
      }

      testWidgets('a longer time asked for: it stays that long', (
        tester,
      ) async {
        final asked = <MethodCall>[];
        answer(tester, (call) async {
          asked.add(call);
          return call.method == actionTimeoutMethod ? 60000 : null;
        });
        await show(tester);
        expect(asked.single.method, actionTimeoutMethod);
        expect(asked.single.arguments, 8000, reason: 'our own 8 s');
        await tester.pump(const Duration(seconds: 59));
        await tester.pumpAndSettle();
        expect(find.text('Undo'), findsOneWidget, reason: 'still at 59 s');
        await tester.pump(const Duration(milliseconds: 1100));
        await tester.pumpAndSettle();
        expect(find.text('Removed.'), findsNothing);
      });

      testWidgets('a shorter time: never under 8 s', (tester) async {
        answer(tester, (call) async => 3000);
        await show(tester);
        await tester.pump(const Duration(seconds: 7));
        await tester.pumpAndSettle();
        expect(find.text('Undo'), findsOneWidget, reason: 'still at 7 s');
        await tester.pump(const Duration(milliseconds: 1500));
        await tester.pumpAndSettle();
        expect(find.text('Removed.'), findsNothing);
      });

      testWidgets('no answer: 8 s', (tester) async {
        answer(tester, (call) async => throw MissingPluginException());
        await show(tester);
        await tester.pump(const Duration(seconds: 7));
        await tester.pumpAndSettle();
        expect(find.text('Undo'), findsOneWidget, reason: 'still at 7 s');
        await tester.pump(const Duration(milliseconds: 1500));
        await tester.pumpAndSettle();
        expect(find.text('Removed.'), findsNothing);
      });

      testWidgets('a failed call: 8 s', (tester) async {
        answer(tester, (call) async => throw PlatformException(code: 'nope'));
        await show(tester);
        await tester.pump(const Duration(seconds: 7));
        await tester.pumpAndSettle();
        expect(find.text('Undo'), findsOneWidget, reason: 'still at 7 s');
        await tester.pump(const Duration(milliseconds: 1500));
        await tester.pumpAndSettle();
        expect(find.text('Removed.'), findsNothing);
      });

      testWidgets('an answer that never comes: shown at once all the same, '
          'and gone after 8 s', (tester) async {
        final never = Completer<Object?>();
        answer(tester, (call) => never.future);
        await show(tester);
        expect(find.text('Removed.'), findsOneWidget, reason: 'not waiting');
        await tester.pump(const Duration(seconds: 7));
        await tester.pumpAndSettle();
        expect(find.text('Undo'), findsOneWidget, reason: 'still at 7 s');
        await tester.pump(const Duration(milliseconds: 1500));
        await tester.pumpAndSettle();
        expect(find.text('Removed.'), findsNothing);
      });

      testWidgets(
        'an iPhone asks nothing: 8 s',
        (tester) async {
          final asked = <MethodCall>[];
          answer(tester, (call) async {
            asked.add(call);
            return 60000;
          });
          await show(tester);
          await tester.pump(const Duration(seconds: 7));
          await tester.pumpAndSettle();
          expect(find.text('Undo'), findsOneWidget, reason: 'still at 7 s');
          await tester.pump(const Duration(milliseconds: 1500));
          await tester.pumpAndSettle();
          expect(find.text('Removed.'), findsNothing);
          expect(asked, isEmpty);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      );

      test('PiggybowActivity answers it, under the same name', () {
        final kotlin = File(
          'android/app/src/main/kotlin/com/burrowsoft/piggybow/PiggybowActivity.kt',
        ).readAsStringSync();
        expect(kotlin, contains('ACTION_TIMEOUT = "$actionTimeoutMethod"'));
        expect(kotlin, contains('getRecommendedTimeoutMillis('));
        expect(kotlin, contains('FLAG_CONTENT_TEXT'));
        expect(kotlin, contains('FLAG_CONTENT_CONTROLS'));
      });
    });
  });

  group('after a key', () {
    testWidgets('it stays, with the focus on its button', (tester) async {
      await show(tester, keys: true);
      expect(find.text('Removed.'), findsOneWidget);
      expect(tester.focusIn(undo()), isTrue);
      await tester.pump(const Duration(minutes: 10));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsOneWidget, reason: 'no time limit');
      expect(tester.focusIn(undo()), isTrue);
    });

    testWidgets('Enter uses it, once; the focus goes where it says after its '
        'button', (tester) async {
      final calls = await show(tester, keys: true);
      expect(find.text('Removed.'), findsOneWidget, reason: 'shown');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(calls, [1]);
      expect(find.text('Removed.'), findsNothing);
      expect(tester.focusIn(byId('row-b')), isTrue);
    });

    testWidgets('Escape closes it, nothing done; the focus goes to the first '
        'of the others still on screen', (tester) async {
      final calls = await show(tester, keys: true);
      expect(find.text('Removed.'), findsOneWidget);
      expect(tester.focusIn(undo()), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      expect(find.text('Removed.'), findsNothing);
      expect(tester.focusIn(byId('row-c')), isTrue);
    });

    testWidgets('Tab out of it closes it, and the focus stays where Tab took '
        'it', (tester) async {
      final calls = await show(tester, keys: true);
      expect(find.text('Removed.'), findsOneWidget);
      expect(tester.focusIn(undo()), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final tabbed = FocusManager.instance.primaryFocus;
      expect(tester.focusIn(undo()), isFalse);
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      expect(find.text('Removed.'), findsNothing, reason: 'closed');
      expect(FocusManager.instance.primaryFocus, same(tabbed));
    });
  });

  group('the ring on its button, after a key', () {
    testWidgets('is the snack bar\'s own text colour, 2 dp', (tester) async {
      await show(tester, keys: true);
      final context = tester.element(undo());
      final side = tester
          .widget<TextButton>(undo())
          .style!
          .side!
          .resolve({WidgetState.focused});
      expect(side, snackFocusSide(context));
      // Its colour, said outright (not through snackFocusSide, which a
      // wrong colour would change too): the snack bar's own text colour.
      final theme = Theme.of(context);
      expect(
        side!.color,
        theme.snackBarTheme.contentTextStyle?.color ??
            theme.colorScheme.onInverseSurface,
      );
      expect(side.width, 2);
    });

    const themes = <PlusPalette?>[null, ...PlusPalette.values];
    for (final p in themes) {
      for (final b in Brightness.values) {
        testWidgets('${p?.name ?? 'strawberry'} ${b.name}: at least 3:1 '
            'against the snack bar', (tester) async {
          late BorderSide side;
          late Color bar;
          await tester.pumpWidget(
            MaterialApp(
              theme: buildTheme(b, plusPalette: p),
              home: Builder(
                builder: (context) {
                  side = snackFocusSide(context);
                  final theme = Theme.of(context);
                  bar =
                      theme.snackBarTheme.backgroundColor ??
                      theme.colorScheme.inverseSurface;
                  return const SizedBox();
                },
              ),
            ),
          );
          expect(
            contrast(side.color, bar),
            greaterThanOrEqualTo(3.0),
            reason: '${side.color} on $bar',
          );
        });
      }
    }
  });

  group('with a screen reader', () {
    for (final keys in [false, true]) {
      testWidgets(
        'it stays until used or closed, and the focus stays where it was '
        '(${keys ? 'after a key' : 'by touch'})',
        (tester) async {
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(accessibleNavigation: true);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
          await show(tester, keys: keys);
          expect(tester.focusIn(undo()), isFalse);
          await tester.pump(const Duration(minutes: 10));
          await tester.pumpAndSettle();
          expect(find.text('Undo'), findsOneWidget, reason: 'no time limit');
        },
      );
    }
  });
}

/// WCAG's contrast ratio between two colours.
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}
