import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// The app's keyboard focus ring for a row the theme can't ring: a ListTile
/// (its shape doesn't follow its states, so Flutter's faint focus band was
/// all it had) or one of our own InkWell rows.
///
/// [keyboardFocusSide] (the palette's text colour, 2 dp: at least 3:1 on
/// every surface a row sits on) is drawn over the row's edge while the
/// row's own focus, the node [builder] gives it, has the focus and focus is
/// shown: with a keyboard or a D-pad. Nothing by touch, even while the row
/// holds the focus; nothing while something inside the row (a button of its
/// own) has it, as that has its own ring. Paint only: the row's size and
/// layout never change.
class FocusRing extends StatefulWidget {
  const FocusRing({super.key, required this.builder, this.radius = 0});

  /// The row, given the focus node to use as its own.
  final Widget Function(BuildContext context, FocusNode focusNode) builder;

  /// The ring's corner radius (0: a full-width row's square edge).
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
              shape: RoundedRectangleBorder(
                side: keyboardFocusSide(context),
                borderRadius: BorderRadius.circular(widget.radius),
              ),
            )
          : const BoxDecoration(),
      child: widget.builder(context, _node),
    );
  }
}
