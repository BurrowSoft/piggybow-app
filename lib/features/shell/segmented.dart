import 'package:flutter/material.dart';

import '../../core/adaptive_choice.dart';
import '../../core/focus_ring.dart';
import '../../core/segment_label.dart';
import '../../core/semantics_id.dart';
import '../../theme/theme.dart';

/// A row of equal segments in one pill (the approved review: Timeline's
/// All days / Moments, Insights' ranges). The selected one takes the accent
/// (colour-roles §3); each segment is a ≥ 48 dp button exposing selected.
/// Its labels share one size, and below 0.75 of it the row shows as chips
/// at full size instead (decision 121, AdaptiveChoice).
class PiggybowSegmented<T> extends StatelessWidget {
  const PiggybowSegmented({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelected,
  });

  /// (id, label, value) per segment, in order.
  final List<(String, String, T)> segments;
  final T selected;
  final ValueChanged<T> onSelected;

  /// The pill's padding around its segments, and a segment's around its
  /// label, a side each.
  static const _pillInset = 4.0;
  static const _labelInset = 8.0;

  @override
  Widget build(BuildContext context) => AdaptiveChoice<T>(
    choices: segments,
    selected: selected,
    onSelected: onSelected,
    style: Theme.of(context).textTheme.labelLarge,
    labelRoom: (context, width) =>
        (width - 2 * _pillInset) / segments.length - 2 * _labelInset,
    pill: _pill,
  );

  Widget _pill(BuildContext context) {
    final palette = context.palette;
    final text = Theme.of(context).textTheme.labelLarge;
    return Container(
      padding: const EdgeInsets.all(_pillInset),
      decoration: BoxDecoration(
        color: palette.pillBackground,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(
        children: [
          for (final (id, label, value) in segments)
            Expanded(
              child: TestId(
                id,
                button: true,
                selected: value == selected,
                // Decision 153: the ring never on the accent. The selected
                // segment's runs outside it, in the pill's 4 dp gutter (1 dp
                // clear of the accent); the others' 2 dp inside them, clear
                // of a selected neighbour.
                child: FocusRing(
                  shape: FocusRingShape.stadium,
                  insets: value == selected
                      ? const EdgeInsets.all(-3)
                      : const EdgeInsets.all(2),
                  builder: (_, focus) => Material(
                  color: value == selected
                      ? palette.accent
                      : Colors.transparent,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    focusNode: focus,
                    onTap: () => onSelected(value),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: _labelInset,
                          ),
                          // One line that shrinks to fit at large text, never
                          // broken mid-word ("Calend / ar", 03 M15), every
                          // segment's at one size (L61).
                          child: SegmentLabel(
                            label,
                            all: [for (final (_, l, _) in segments) l],
                            style: text?.copyWith(
                              color: value == selected
                                  ? palette.onAccent
                                  : palette.text,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
