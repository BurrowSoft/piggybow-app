import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show appFlavor;

import 'semantics_id.dart';

/// Staging builds only (a compile-time constant): what a snack bar's
/// message does with its clock, to the device's log, so a run on a phone
/// shows it. Events and reasons only, never a message's words. Store builds
/// log nothing.
const kSnackLog = appFlavor == 'staging';

/// One line to the log, in staging builds only ([kSnackLog]).
void snackLog(String what) {
  if (kSnackLog) debugPrint('snack: $what');
}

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
///
/// With [closeAfter], the message closes itself once that time is up (the
/// reason is a timeout), on its own clock: a snack bar's own timer starts
/// only once its entrance has finished on a route that's on top, and a phone
/// can miss that. Never while a screen reader is on, nor once the button was
/// used.
class SnackMessage extends StatefulWidget {
  const SnackMessage({
    super.key,
    required this.lines,
    required this.action,
    required this.onAction,
    this.actionId,
    this.closeAfter,
  });

  /// The message, a line each: the first says what happened.
  final List<String> lines;

  /// The button's label.
  final String action;

  /// What the button does, after the snack bar is closed. Called once.
  final VoidCallback onAction;

  /// The button's id for tests, when it needs one.
  final String? actionId;

  /// How long the message shows before it closes itself, or null to leave
  /// that to the snack bar.
  final Duration? closeAfter;

  @override
  State<SnackMessage> createState() => _SnackMessageState();
}

class _SnackMessageState extends State<SnackMessage> {
  /// The button was used: it does nothing more.
  bool _used = false;

  Timer? _close;

  @override
  void initState() {
    super.initState();
    final after = widget.closeAfter;
    if (after != null) _close = Timer(after, _timeUp);
    snackLog('message shown, clock ${after?.inMilliseconds} ms');
  }

  void _timeUp() {
    snackLog(
      'clock up: mounted=$mounted used=$_used '
      'screenReader=${mounted ? MediaQuery.accessibleNavigationOf(context) : null}',
    );
    if (!mounted || _used) return;
    if (MediaQuery.accessibleNavigationOf(context)) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.hideCurrentSnackBar(reason: SnackBarClosedReason.timeout);
  }

  @override
  void dispose() {
    snackLog('message gone (used=$_used)');
    _close?.cancel();
    super.dispose();
  }

  void _act() {
    if (_used) return;
    _close?.cancel();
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
