import 'dart:math' as math;

import 'package:flutter/material.dart';

/// One label in a row of segments: one line, whole, and shrunk only if it
/// must, by the same factor as the others in its row, so a row's labels are
/// always one size. It sits centred in a box as wide as the widest of [all]
/// (measured in this label's own style), and that box shrinks to fit: the
/// widest label sets the factor for every label. Where nothing has to
/// shrink, the label sits exactly where it would on its own.
class SegmentLabel extends StatelessWidget {
  const SegmentLabel(this.text, {super.key, required this.all, this.style});

  final String text;

  /// Every label in the row, this one included.
  final List<String> all;

  /// Merged over the segment's own text style, as on a Text.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final effective = DefaultTextStyle.of(context).style.merge(style);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    var widest = 0.0;
    for (final label in all) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: effective, locale: locale),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        // A little room, so the widest is never cut by a rounding; centred,
        // so it moves nothing.
        width: widest + 1,
        child: Text(
          text,
          style: style,
          textAlign: TextAlign.center,
          maxLines: 1,
          softWrap: false,
        ),
      ),
    );
  }
}
