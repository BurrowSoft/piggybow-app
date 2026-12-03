import 'dart:async';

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
///
/// With [closeAfter], the message closes itself once that time is up (the
/// reason is a timeout), on its own clock: a snack bar's own timer starts
/// only once its entrance has finished on a route that's on top, and a phone
/// can miss that. Never while a screen reader is on, nor once the button was
/// used.
///
/// With [takeFocus] (the phone used by keys, F-UNDO-1), the button takes the
/// focus once the message shows: Enter uses it, Escape closes the message,
/// and the focus leaving it (Tab) closes it too. After the button or Escape,
/// [onFocusLeft] says where the focus goes; after Tab, it's already gone
/// where Tab took it.
/// The keyboard focus ring inside a snack bar: its own text colour, 2 dp. The
/// app's ring (the palette's text colour) is dark on the dark snack bar of a
/// light theme, and light on the light one of a dark theme: it would not show
/// (F-UNDO-1).
BorderSide snackFocusSide(BuildContext context) {
  final theme = Theme.of(context);
  return BorderSide(
    color:
        theme.snackBarTheme.contentTextStyle?.color ??
        theme.colorScheme.onInverseSurface,
    width: 2,
  );
}

class SnackMessage extends StatefulWidget {
  const SnackMessage({
    super.key,
    required this.lines,
    required this.action,
    required this.onAction,
    this.actionId,
    this.closeAfter,
    this.closeAtLeast,
    this.takeFocus = false,
    this.onFocusLeft,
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

  /// A longer time it closes after instead, once known (Android's "Time to
  /// take action", F-UNDO-1): it only ever adds to [closeAfter], and an
  /// answer that never comes, or comes too late, leaves [closeAfter].
  final Future<Duration>? closeAtLeast;

  /// The button takes the focus once the message shows.
  final bool takeFocus;

  /// After the button or Escape, when the message had the focus: the screen
  /// it was on (its route's own content), and whether the button was used.
  final void Function(BuildContext? screen, {required bool used})? onFocusLeft;

  @override
  State<SnackMessage> createState() => _SnackMessageState();
}

class _SnackMessageState extends State<SnackMessage> {
  /// The button was used: it does nothing more.
  bool _used = false;

  Timer? _close;

  /// The button's focus.
  final _button = FocusNode(debugLabel: 'snack-action');

  /// The focus was in the message: it went there.
  bool _had = false;

  /// Its button or Escape is closing it: the focus leaving says nothing.
  bool _closing = false;

  /// The screen it shows on, once it took the focus.
  BuildContext? _screen;

  /// Time added to [SnackMessage.closeAfter] by [SnackMessage.closeAtLeast].
  Duration _more = Duration.zero;

  @override
  void initState() {
    super.initState();
    final after = widget.closeAfter;
    if (after != null) {
      _close = Timer(after, _timeUp);
      final atLeast = widget.closeAtLeast;
      if (atLeast != null) {
        unawaited(
          atLeast.then((at) {
            if (at > after) _more = at - after;
          }),
        );
      }
    }
    if (widget.takeFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _takeFocus());
    }
  }

  /// Only on the screen on top: a snack bar shows on the one under it too
  /// while a screen comes or goes.
  void _takeFocus() {
    if (!mounted || _used) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    _screen = route?.subtreeContext;
    _button.requestFocus();
  }

  /// Still showing (not on its way out, nor replaced).
  bool get _shown {
    final bar = context.findAncestorWidgetOfExactType<SnackBar>();
    final status = bar?.animation?.status;
    return status == null ||
        status == AnimationStatus.forward ||
        status == AnimationStatus.completed;
  }

  void _focusChanged(bool has) {
    if (has) {
      _had = true;
      return;
    }
    // Tab out of it: closed; the focus stays where Tab took it.
    if (!_had || _closing || !mounted || !_shown) return;
    _closing = true;
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
  }

  /// Escape: closed, nothing done.
  void _dismiss() {
    if (_closing || _used || !_shown) return;
    _closing = true;
    _close?.cancel();
    ScaffoldMessenger.maybeOf(
      context,
    )?.hideCurrentSnackBar(reason: SnackBarClosedReason.dismiss);
    widget.onFocusLeft?.call(_screen, used: false);
  }

  void _timeUp() {
    if (!mounted || _used) return;
    // The phone asked for longer: the rest of that time first.
    if (_more > Duration.zero) {
      final more = _more;
      _more = Duration.zero;
      _close = Timer(more, _timeUp);
      return;
    }
    if (MediaQuery.accessibleNavigationOf(context)) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.hideCurrentSnackBar(reason: SnackBarClosedReason.timeout);
  }

  @override
  void dispose() {
    _close?.cancel();
    _button.dispose();
    super.dispose();
  }

  void _act() {
    if (_used) return;
    _close?.cancel();
    final focused = _had && _button.hasFocus;
    _closing = true;
    setState(() => _used = true);
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    widget.onAction();
    if (focused) widget.onFocusLeft?.call(_screen, used: true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ring = snackFocusSide(context);
    Widget button = TextButton(
      style:
          TextButton.styleFrom(
            foregroundColor:
                theme.snackBarTheme.actionTextColor ??
                theme.colorScheme.inversePrimary,
          ).copyWith(
            // Shown only while the phone is used by keys, as the app's own.
            side: WidgetStateProperty.resolveWith(
              (states) =>
                  states.contains(WidgetState.focused) &&
                      FocusManager.instance.highlightMode ==
                          FocusHighlightMode.traditional
                  ? ring
                  : null,
            ),
          ),
      focusNode: _button,
      onPressed: _used ? null : _act,
      child: Text(widget.action),
    );
    final id = widget.actionId;
    if (id != null) button = TestId(id, button: true, child: button);
    // Escape closes it, and the focus leaving it too, while it has the focus;
    // nothing changes for touch or a screen reader.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onFocusChange: _focusChanged,
      child: Actions(
        actions: {
          DismissIntent: CallbackAction<DismissIntent>(
            onInvoke: (_) {
              _dismiss();
              return null;
            },
          ),
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, line) in widget.lines.indexed) ...[
              if (i > 0) const SizedBox(height: 4),
              Text(line),
            ],
            Align(alignment: AlignmentDirectional.centerEnd, child: button),
          ],
        ),
      ),
    );
  }
}
