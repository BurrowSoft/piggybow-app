import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// What a ring follows: the control's own outline.
enum FocusRingShape {
  /// A rounded rectangle: a row, a category tile, a goal card.
  rounded,

  /// A circle: a key of the lock's keypad.
  circle,

  /// A stadium: a segment of the pill, a tab's indicator.
  stadium,
}

/// The app's keyboard focus ring for a control the theme can't ring: a
/// ListTile (its shape doesn't follow its states, so Flutter's faint focus
/// band was all it had), one of our own InkWell rows, and the tiles, cards,
/// keys, pill segments and tabs that show only Flutter's faint overlay.
///
/// [keyboardFocusSide] (the palette's text colour, 2 dp: at least 3:1 on
/// every surface these sit on) is drawn over the control while its own
/// focus has the focus and focus is shown: with a keyboard or a D-pad.
/// Where it runs is [insets] from the control's edges: in by a positive
/// amount, out by a negative one (decision 153: outside the pill's
/// accent-filled segment, in its gutter; inside everything else). A
/// full-width row's are [FocusRingBorder.rowInsets]: its sides are the
/// screen's, which on some phones curves away there. Nothing by touch, even
/// while the control holds the focus; nothing while something inside it (a
/// button of its own) has it, as that has its own ring. Paint only: the
/// control's size and layout never change.
class FocusRing extends StatefulWidget {
  /// Rings the control [builder] builds with the focus node it's given.
  const FocusRing({
    super.key,
    required Widget Function(BuildContext context, FocusNode focusNode)
    this.builder,
    this.radius = 8,
    this.insets = FocusRingBorder.rowInsets,
    this.shape = FocusRingShape.rounded,
  }) : child = null,
       focusNode = null;

  /// Rings [child] while [focusNode], a control's own focus used around it
  /// (a tab's ink, whose indicator is the part to ring), has the focus.
  const FocusRing.around({
    super.key,
    required FocusNode this.focusNode,
    required Widget this.child,
    this.radius = 8,
    this.insets = EdgeInsets.zero,
    this.shape = FocusRingShape.rounded,
  }) : builder = null;

  /// The control, given the focus node to use as its own.
  final Widget Function(BuildContext context, FocusNode focusNode)? builder;

  /// The part to ring, with [focusNode]: [FocusRing.around].
  final Widget? child;

  /// The control's own focus, with [child]: [FocusRing.around].
  final FocusNode? focusNode;

  /// A [FocusRingShape.rounded] ring's corner radius.
  final double radius;

  /// Where the ring runs from the control's edges: in when positive, out
  /// when negative.
  final EdgeInsets insets;

  final FocusRingShape shape;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  FocusNode? _own;

  FocusNode _nodeOf(FocusRing w) =>
      w.focusNode ?? (_own ??= FocusNode(debugLabel: 'FocusRing'));

  @override
  void initState() {
    super.initState();
    _nodeOf(widget).addListener(_changed);
    FocusManager.instance.addHighlightModeListener(_modeChanged);
  }

  @override
  void didUpdateWidget(FocusRing old) {
    super.didUpdateWidget(old);
    final was = _nodeOf(old);
    final now = _nodeOf(widget);
    if (!identical(was, now)) {
      was.removeListener(_changed);
      now.addListener(_changed);
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_modeChanged);
    _nodeOf(widget).removeListener(_changed);
    _own?.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _modeChanged(FocusHighlightMode mode) => _changed();

  @override
  Widget build(BuildContext context) {
    final node = _nodeOf(widget);
    final shown =
        node.hasPrimaryFocus &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: shown
          ? ShapeDecoration(
              shape: FocusRingBorder(
                side: keyboardFocusSide(context),
                radius: widget.radius,
                insets: widget.insets,
                shape: widget.shape,
              ),
            )
          : const BoxDecoration(),
      child: widget.builder?.call(context, node) ?? widget.child!,
    );
  }
}

/// The ring's shape: [shape] (rounded with [radius] corners, a circle or a
/// stadium), [insets] from the control's edges (in when positive, out when
/// negative). The stroke is drawn inside that outline, so nothing is
/// painted beyond it.
class FocusRingBorder extends OutlinedBorder {
  const FocusRingBorder({
    super.side,
    this.radius = 8,
    this.insets = rowInsets,
    this.shape = FocusRingShape.rounded,
  });

  /// A full-width row's: 4 dp in from its left and right edges, along its
  /// top and bottom.
  static const rowInsets = EdgeInsets.symmetric(horizontal: 4);

  /// A [FocusRingShape.rounded] ring's corner radius.
  final double radius;

  /// Where the ring runs from the control's edges.
  final EdgeInsets insets;

  final FocusRingShape shape;

  OutlinedBorder get _ring => switch (shape) {
    FocusRingShape.rounded => RoundedRectangleBorder(
      side: side,
      borderRadius: BorderRadius.circular(radius),
    ),
    FocusRingShape.circle => CircleBorder(side: side),
    FocusRingShape.stadium => StadiumBorder(side: side),
  };

  Rect _within(Rect rect) {
    final r = insets.deflateRect(rect);
    return Rect.fromLTRB(
      r.left,
      r.top,
      math.max(r.left, r.right),
      math.max(r.top, r.bottom),
    );
  }

  @override
  EdgeInsetsGeometry get dimensions => _ring.dimensions;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      _ring.getInnerPath(_within(rect), textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      _ring.getOuterPath(_within(rect), textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) =>
      _ring.paint(canvas, _within(rect), textDirection: textDirection);

  @override
  FocusRingBorder copyWith({BorderSide? side}) => FocusRingBorder(
    side: side ?? this.side,
    radius: radius,
    insets: insets,
    shape: shape,
  );

  @override
  FocusRingBorder scale(double t) => FocusRingBorder(
    side: side.scale(t),
    radius: radius * t,
    insets: insets * t,
    shape: shape,
  );

  @override
  bool operator ==(Object other) =>
      other is FocusRingBorder &&
      other.side == side &&
      other.radius == radius &&
      other.insets == insets &&
      other.shape == shape;

  @override
  int get hashCode => Object.hash(side, radius, insets, shape);
}
