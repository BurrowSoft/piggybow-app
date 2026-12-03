import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/theme/palettes.dart';
import 'package:piggybow/theme/theme.dart';

/// Errors are gentle (a field's, "Something went wrong", a wrong PIN): a soft
/// terracotta, or a theme's own pair where its accent is itself near
/// terracotta, never Material's alarm red. In every theme, light and dark,
/// an error reads apart from a focused field (its hue at least 30° from the
/// theme's primary), its text is 4.5:1 and its border 3:1 on every surface an
/// error sits on, and the error never relies on colour alone: Flutter's error
/// text says it in words.
void main() {
  double luminance(Color c) {
    double ch(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
  }

  double contrast(Color a, Color b) {
    final la = luminance(a), lb = luminance(b);
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  /// How far apart two colours' hues are, in degrees (0 to 180).
  double hueApart(Color a, Color b) {
    final d = (HSLColor.fromColor(a).hue - HSLColor.fromColor(b).hue).abs();
    return math.min(d, 360 - d);
  }

  const themes = <PlusPalette?>[null, ...PlusPalette.values];
  String nameOf(PlusPalette? p) => p?.name ?? 'strawberry';

  /// Each theme's error pair (light, dark): terracotta but in Apricot, whose
  /// accent is orange and takes a berry red.
  const pairs = <String, (Color, Color)>{
    'strawberry': (Color(0xFFA14A32), Color(0xFFE8957A)),
    'plum': (Color(0xFFA14A32), Color(0xFFE8957A)),
    'apricot': (Color(0xFFA6364F), Color(0xFFF08A9E)),
    'blueberry': (Color(0xFFA14A32), Color(0xFFE8957A)),
  };

  test('every theme is listed here, with its pair', () {
    expect(pairs.keys, [for (final p in themes) nameOf(p)]);
  });

  for (final p in themes) {
    for (final b in Brightness.values) {
      final label = '${nameOf(p)} ${b.name}';
      test('$label: its own error pair, not Material\'s red', () {
        final s = buildTheme(b, plusPalette: p).colorScheme;
        final (light, dark) = pairs[nameOf(p)]!;
        expect(s.error, b == Brightness.dark ? dark : light);
        // The control: what Material would have given, from the same seed.
        final material = ColorScheme.fromSeed(
          seedColor: paletteSeed(p),
          brightness: b,
        ).error;
        expect(s.error, isNot(material), reason: '$label: not Material\'s');
      });

      test('$label: an error reads apart from a focused field', () {
        final s = buildTheme(b, plusPalette: p).colorScheme;
        expect(
          hueApart(s.error, s.primary),
          greaterThanOrEqualTo(30),
          reason: '$label: error ${s.error}, primary ${s.primary}',
        );
      });

      test('$label: error text 4.5:1 and its border 3:1 where errors sit', () {
        final c = paletteColours(p, b);
        final s = buildTheme(b, plusPalette: p).colorScheme;
        for (final (surface, colour) in [
          ('page', c.background),
          ('surface', s.surface),
          ('pill', c.pillBackground),
          ('sheet / card', s.surfaceContainerLow),
          ('dialog', s.surfaceContainerHigh),
        ]) {
          final ratio = contrast(s.error, colour);
          expect(ratio, greaterThanOrEqualTo(4.5), reason: '$label: text on $surface');
          expect(ratio, greaterThanOrEqualTo(3), reason: '$label: border on $surface');
        }
        expect(
          contrast(s.onError, s.error),
          greaterThanOrEqualTo(4.5),
          reason: '$label: on the error colour',
        );
        expect(
          contrast(s.onErrorContainer, s.errorContainer),
          greaterThanOrEqualTo(4.5),
          reason: '$label: on the error container',
        );
      });
    }
  }

  testWidgets("a field's error uses the theme's error colour, in words", (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const Scaffold(
          body: TextField(
            decoration: InputDecoration(
              labelText: 'Name',
              errorText: 'Give your goal a name.',
            ),
          ),
        ),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text('Give your goal a name.'),
        matching: find.byType(RichText),
      ),
    );
    expect(paragraph.text.style?.color, const Color(0xFFA14A32));
  });
}
