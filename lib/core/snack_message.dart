import 'package:flutter/material.dart';

import 'semantics_id.dart';

/// A snack bar's message with its button under it: the lines take the snack
/// bar's full width, and the button has its own row at the end, in the
/// colour a snack bar gives its own action. A snack bar's own action, once it
/// moves under a long message, still keeps 40% of the row beside the message
/// empty, so the words would wrap at 60% of the width; this is used in its
/// place (the snack bar then has no action of its own). The button is a real
/// button for screen readers (named, focusable, at least 48 dp), closes the
/// snack bar before it does what it says, and does it once only: while the
/// snack bar goes away, a second tap does nothing, as with a snack bar's own
/// action.
class SnackMessage extends StatefulWidget {
  const SnackMessage({
    super.key,
    required this.lines,
    required this.action,
    required this.onAction,
    this.actionId,
  });

  /// The message, a line each: the first says what happened.
  final List<String> lines;

  /// The button's label.
  final String action;

  /// What the button does, after the snack bar is closed. Called once.
  final VoidCallback onAction;

  /// The button's id for tests, when it needs one.
  final String? actionId;

  @override
  State<SnackMessage> createState() => _SnackMessageState();
}

class _SnackMessageState extends State<SnackMessage> {
  /// The button was used: it does nothing more.
  bool _used = false;

  void _act() {
    if (_used) return;
    setState(() => _used = true);
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    widget.onAction();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget button = TextButton(
      style: TextButton.styleFrom(
        foregroundColor:
            theme.snackBarTheme.actionTextColor ??
            theme.colorScheme.inversePrimary,
      ),
      onPressed: _used ? null : _act,
      child: Text(widget.action),
    );
    final id = widget.actionId;
    if (id != null) button = TestId(id, button: true, child: button);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, line) in widget.lines.indexed) ...[
          if (i > 0) const SizedBox(height: 4),
          Text(line),
        ],
        Align(alignment: AlignmentDirectional.centerEnd, child: button),
      ],
    );
  }
}
