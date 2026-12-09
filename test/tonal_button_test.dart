import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/tonal_button.dart';
import 'package:piggybow/theme/palettes.dart';
import 'package:piggybow/theme/theme.dart';

/// A tonal button is quieter than the main action. The theme's
/// filled-button style gives every FilledButton the accent fill, `.tonal`
/// too, so tonal buttons go through TonalButton, which keeps the tonal
/// colours, and no screen uses FilledButton.tonal directly.
void main() {
  const themes = <PlusPalette?>[null, ...PlusPalette.values];
  for (final p in themes) {
    for (final b in Brightness.values) {
      testWidgets('${p?.name ?? 'strawberry'} ${b.name}: a TonalButton is tonal, not the accent', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(b, plusPalette: p),
            home: Scaffold(
              body: Column(
                children: [
                  TonalButton(onPressed: () {}, child: const Text('Tonal')),
                  FilledButton(onPressed: () {}, child: const Text('Main')),
                ],
              ),
            ),
          ),
        );
        final colors = Theme.of(tester.element(find.text('Tonal'))).colorScheme;
        // Each button found by its own label: a TonalButton is a
        // FilledButton inside too, so finding by type alone would mix them.
        Material fill(String label) => tester.widget<Material>(
              find.ancestor(of: find.text(label), matching: find.byType(Material)).first,
            );
        Color? ink(String text) => tester.widget<RichText>(
              find.descendant(of: find.text(text), matching: find.byType(RichText)),
            ).text.style?.color;
        // The theme does give a plain filled button the accent.
        expect(fill('Main').color, colors.primary);
        expect(fill('Tonal').color, colors.secondaryContainer);
        expect(fill('Tonal').color, isNot(colors.primary));
        expect(ink('Tonal'), colors.onSecondaryContainer);
      });
    }
  }

  test('no screen uses FilledButton.tonal directly: tonal buttons are TonalButton', () {
    final direct = <String>[];
    final users = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll(r'\', '/');
      final source = f.readAsStringSync();
      if (RegExp(r'FilledButton\.tonal\(').hasMatch(source)) direct.add(path);
      if (RegExp(r'\bTonalButton\(').hasMatch(source) && path != 'lib/core/tonal_button.dart') users.add(path);
    }
    expect(direct, ['lib/core/tonal_button.dart']);
    users.sort();
    expect(users, [
      'lib/features/challenges/challenges_screen.dart',
      'lib/features/review/year_review_card.dart',
      'lib/features/summary/patterns_view.dart',
    ]);
  });
}
