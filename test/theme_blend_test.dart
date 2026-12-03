import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/theme/theme.dart';

/// A theme change (light to dark, or the other way) is animated: Flutter
/// blends the two themes, and every part of them must blend with no error.
/// The chips' side is read with no state at all while it does.
void main() {
  final light = buildTheme(Brightness.light);
  final dark = buildTheme(Brightness.dark);

  test('light and dark blend both ways, the chips included', () {
    for (final t in [0.0, 0.5, 1.0]) {
      expect(() => ThemeData.lerp(light, dark, t), returnsNormally, reason: 'light → dark at $t');
      expect(() => ThemeData.lerp(dark, light, t), returnsNormally, reason: 'dark → light at $t');
      expect(
        () => ChipThemeData.lerp(light.chipTheme, dark.chipTheme, t),
        returnsNormally,
        reason: 'the chips at $t',
      );
    }
  });

  test("a chip with no state has Material 3's outline, in each theme", () {
    for (final theme in [light, dark]) {
      final side = WidgetStateProperty.resolveAs<BorderSide?>(theme.chipTheme.side, <WidgetState>{});
      expect(side, BorderSide(color: theme.colorScheme.outlineVariant));
    }
  });
}
