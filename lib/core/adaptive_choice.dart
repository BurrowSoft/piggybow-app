import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'chip_label.dart';
import 'semantics_id.dart';

/// The smallest shared scale at which a row of choices stays a pill of
/// segments; below it, the choices show as chips at full size.
const minPillScale = 0.75;

/// Tests only: every row a pill, to read the scale it draws at.
@visibleForTesting
bool debugForcePill = false;

/// One of a few choices (a filter, a type, a range): the row's [pill] of
/// segments while its labels fit at [minPillScale] of their size or more
/// (all at one size, SegmentLabel), and below that the same [choices] as
/// chips at full size, wrapping onto more lines, so a large text size never
/// makes them smaller than a normal one. Decided by measuring, before
/// building: the widest label in [style] against [labelRoom], the room one
/// label has in the pill for the row's width. The same test ids, the same
/// selection and the same semantics either way.
class AdaptiveChoice<T> extends StatelessWidget {
  const AdaptiveChoice({
    super.key,
    required this.choices,
    required this.selected,
    required this.onSelected,
    required this.labelRoom,
    required this.pill,
    this.style,
  });

  /// (test id, label, value) per choice, in order.
  final List<(String, String, T)> choices;
  final T selected;
  final ValueChanged<T> onSelected;

  /// The room one label has in the pill when the row is [width] wide.
  final double Function(BuildContext context, double width) labelRoom;

  /// The row as a pill of segments.
  final WidgetBuilder pill;

  /// The labels' style in the pill (the theme's labelLarge when null).
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final scale = pillScale(
          context,
          [for (final (_, label, _) in choices) label],
          labelRoom(context, box.maxWidth),
          style: style ?? Theme.of(context).textTheme.labelLarge,
        );
        if (debugForcePill || scale >= minPillScale) return pill(context);
        // From the row's start edge, like the screen's other rows, never
        // centred by a column around it.
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: ChipWrap(
            chips: (rowWidth) => [
              for (final (id, label, value) in choices)
                TestId(
                  id,
                  button: true,
                  selected: value == selected,
                  child: ChoiceChip(
                    label: ChipLabel(label, rowWidth: rowWidth),
                    selected: value == selected,
                    showCheckmark: false,
                    onSelected: (_) => onSelected(value),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The scale a pill's labels share (SegmentLabel's): the widest of [labels]
/// in [style], plus SegmentLabel's 1 dp of room, into [room]; at most 1.
double pillScale(
  BuildContext context,
  List<String> labels,
  double room, {
  TextStyle? style,
}) {
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  final locale = Localizations.maybeLocaleOf(context);
  var widest = 0.0;
  for (final label in labels) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: style, locale: locale),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    widest = math.max(widest, painter.width);
    painter.dispose();
  }
  if (room <= 0) return 0;
  return math.min(1.0, room / (widest + 1));
}

/// The room one label has in a Material SegmentedButton [width] wide with
/// [count] segments: an equal share, less the padding a segment's button
/// has. Flutter's own TextButton padding, read here rather than copied, so
/// an upgrade can't make the two disagree. (A segment is a TextButton with
/// no padding of its own, so its default style's is the one it has.)
double segmentedButtonLabelRoom(BuildContext context, double width, int count) {
  final padding = const TextButton(onPressed: null, child: SizedBox.shrink())
      .defaultStyleOf(context)
      .padding
      ?.resolve(const <WidgetState>{});
  final horizontal = padding?.resolve(Directionality.of(context)).horizontal ?? 0;
  return width / count - horizontal;
}
