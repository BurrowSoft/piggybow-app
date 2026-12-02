import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../journal/entry.dart';

/// A feeling's colour in the month calendar (feature 36): the same in every
/// theme (it doesn't follow the accent), one shade for light and one for
/// dark, each at least 3:1 on the page, and never red. Worth it is sage,
/// Not sure ochre, Not really slate blue.
Color feelingMarkColor(Feeling feeling, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  return switch (feeling) {
    Feeling.worthIt => dark ? const Color(0xFF8CC79B) : const Color(0xFF4F8A5E),
    Feeling.notSure => dark ? const Color(0xFFD9B25E) : const Color(0xFF8F6A1E),
    Feeling.notReally =>
      dark ? const Color(0xFF9DB0E0) : const Color(0xFF5468A0),
  };
}

/// A feeling's mark: its own shape in its own colour (a circle, a diamond,
/// a short bar), so it never rests on colour alone. Silent to screen
/// readers: the day's label says it in words.
class FeelingMark extends StatelessWidget {
  const FeelingMark(this.feeling, {super.key, this.size = 7});

  final Feeling feeling;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colour = feelingMarkColor(feeling, Theme.of(context).brightness);
    final Widget shape = switch (feeling) {
      Feeling.worthIt => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
      ),
      Feeling.notSure => Transform.rotate(
        angle: math.pi / 4,
        child: Container(width: size * 0.75, height: size * 0.75, color: colour),
      ),
      Feeling.notReally => Container(
        width: size * 1.4,
        height: size * 0.45,
        decoration: BoxDecoration(
          color: colour,
          borderRadius: BorderRadius.circular(size),
        ),
      ),
    };
    return ExcludeSemantics(
      child: SizedBox(
        width: feeling == Feeling.notReally ? size * 1.4 : size,
        height: size,
        child: Center(child: shape),
      ),
    );
  }
}
