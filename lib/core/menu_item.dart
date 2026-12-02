import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// A popup menu's item with the app's keyboard focus ring around it while it
/// has keyboard focus (Flutter's own focus overlay alone is too faint to
/// see), and nothing when the menu is used by touch. Flutter's padding for
/// the item moves inside the ring, so the item looks as Flutter's does.
PopupMenuItem<T> appMenuItem<T>({required T value, required Widget child}) =>
    PopupMenuItem<T>(
      value: value,
      padding: EdgeInsets.zero,
      child: KeyboardFocusRing(child: child),
    );

/// [keyboardFocusSide] (the palette's text colour) around the whole of
/// [child]'s row, at least 48 dp high and as wide as it can be, while the
/// nearest focus (a menu item's own) has it and focus is shown: with a
/// keyboard or a D-pad, never on touch.
class KeyboardFocusRing extends StatefulWidget {
  const KeyboardFocusRing({super.key, required this.child});

  final Widget child;

  @override
  State<KeyboardFocusRing> createState() => _KeyboardFocusRingState();
}

class _KeyboardFocusRingState extends State<KeyboardFocusRing> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_modeChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_modeChanged);
    super.dispose();
  }

  void _modeChanged(FocusHighlightMode mode) {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final shown =
        Focus.of(context).hasPrimaryFocus &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
      alignment: AlignmentDirectional.centerStart,
      // Flutter's own padding for a Material 3 menu item.
      padding: const EdgeInsets.symmetric(horizontal: 12),
      foregroundDecoration: shown
          ? ShapeDecoration(
              shape: RoundedRectangleBorder(
                side: keyboardFocusSide(context),
                borderRadius: BorderRadius.circular(4),
              ),
            )
          : null,
      child: widget.child,
    );
  }
}
