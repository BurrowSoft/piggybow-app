import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// The app's keyboard focus ring for a row the theme can't ring: a ListTile
/// (its shape doesn't follow its states, so Flutter's faint focus band was
/// all it had) or one of our own InkWell rows.
///
/// [keyboardFocusSide] (the palette's text colour, 2 dp: at least 3:1 on
/// every surface a row sits on) is drawn over the row while the row's own
/// focus, the node [builder] gives it, has the focus and focus is shown:
/// with a keyboard or a D-pad. It runs along the row's top and bottom, but
/// [FocusRingBorder.inset] in from its left and right edges, with rounded
/// corners: a full-width row's sides are the screen's, which on some phones
/// curves away there. Nothing by touch, even while the row holds the focus;
/// nothing while something inside the row (a button of its own) has it, as
/// that has its own ring. Paint only: the row's size and layout never change.
class FocusRing extends StatefulWidget {
  const FocusRing({super.key, required this.builder, this.radius = 8});

  /// The row, given the focus node to use as its own.
  final Widget Function(BuildContext context, FocusNode focusNode) builder;

  /// The ring's corner radius.
  final double radius;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  final _node = FocusNode(debugLabel: 'FocusRing');

  @override
  void initState() {
    super.initState();
    _node.addListener(_changed);
    FocusManager.instance.addHighlightModeListener(_modeChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_modeChanged);
    _node
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _modeChanged(FocusHighlightMode mode) => _changed();

  @override
  Widget build(BuildContext context) {
    final shown =
        _node.hasPrimaryFocus &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: shown
          ? ShapeDecoration(
              shape: FocusRingBorder(side: keyboardFocusSide(context), radius: widget.radius),
            )
          : const BoxDecoration(),
      child: widget.builder(context, _node),
    );
  }
}

/// The row ring's shape: a rounded rectangle [inset] dp in from the row's
/// left and right edges, along its top and bottom. The stroke is drawn
/// inside it, so nothing is painted nearer the sides than [inset].
class FocusRingBorder extends OutlinedBorder {
  const FocusRingBorder({super.side, this.radius = 8});

  /// How far in from the row's left and right edges the ring runs.
  static const inset = 4.0;

  /// The corners' radius.
  final double radius;

  RoundedRectangleBorder get _ring =>
      RoundedRectangleBorder(side: side, borderRadius: BorderRadius.circular(radius));

  Rect _within(Rect rect) {
    final left = rect.left + inset;
    return Rect.fromLTRB(left, rect.top, math.max(left, rect.right - inset), rect.bottom);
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
  FocusRingBorder copyWith({BorderSide? side}) => FocusRingBorder(side: side ?? this.side, radius: radius);

  @override
  FocusRingBorder scale(double t) => FocusRingBorder(side: side.scale(t), radius: radius * t);

  @override
  bool operator ==(Object other) => other is FocusRingBorder && other.side == side && other.radius == radius;

  @override
  int get hashCode => Object.hash(side, radius);
}
