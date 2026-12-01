import 'package:flutter/material.dart';

/// A row of chips that wraps onto more rows, 8 dp apart, which gives each
/// chip the row's width for its [ChipLabel].
class ChipWrap extends StatelessWidget {
  const ChipWrap({super.key, required this.chips});

  /// The chips, built for a row this wide.
  final List<Widget> Function(double rowWidth) chips;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) =>
        Wrap(spacing: 8, runSpacing: 8, children: chips(box.maxWidth)),
  );
}

/// A chip's label that wraps in whole words, rather than fading out at the
/// chip's edge: a chip's own label is one line, faded, so a long label (the
/// feelings in German at large text) loses its end. [rowWidth] is the width
/// of the row the chip sits in (a LayoutBuilder around the chips gives it);
/// the label measures and draws at that width less the chip's padding, so
/// the chip is as tall as its lines.
class ChipLabel extends StatelessWidget {
  const ChipLabel(this.text, {super.key, required this.rowWidth});

  final String text;
  final double rowWidth;

  /// A chip's padding and its label's, at their widest (normal text size):
  /// how much narrower than the row a label is.
  static const chipInsets = 32.0;

  @override
  Widget build(BuildContext context) {
    final width = rowWidth > chipInsets ? rowWidth - chipInsets : 0.0;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: Text(
        text,
        softWrap: true,
        // As many lines as the words need: a word never splits, and a line
        // is never cut (the layout check fails a faded or cut line).
        maxLines: 8,
        overflow: TextOverflow.visible,
      ),
    );
  }
}
