import 'package:flutter/widgets.dart';

/// Keeps the keyboard's focus fully in view in [child]'s scrolling list:
/// when the focus moves by keyboard to an item inside it, the item is
/// revealed with [margin] around it, so its focus ring, drawn just outside
/// the item, is never cut at the list's edge (Flutter scrolls a focused
/// item only to the edge itself, as where a list meets a pinned bar). An
/// item already in view with that room doesn't move; touch use scrolls
/// nothing.
class RevealFocused extends StatefulWidget {
  const RevealFocused({super.key, this.margin = 8, required this.child});

  final double margin;
  final Widget child;

  @override
  State<RevealFocused> createState() => _RevealFocusedState();
}

class _RevealFocusedState extends State<RevealFocused> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_focusMoved);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_focusMoved);
    super.dispose();
  }

  void _focusMoved() {
    if (!mounted || FocusManager.instance.highlightMode != FocusHighlightMode.traditional) return;
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null || !_inside(focused)) return;
    // After the frame the move made: the list has scrolled to the item's
    // edge by then, and the item has its size.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !focused.mounted) return;
      final box = focused.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) return;
      box.showOnScreen(rect: (Offset.zero & box.size).inflate(widget.margin));
    });
  }

  /// Whether [element] is in this widget's subtree.
  bool _inside(BuildContext element) {
    var found = false;
    element.visitAncestorElements((ancestor) {
      found = identical(ancestor, context);
      return !found;
    });
    return found;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
