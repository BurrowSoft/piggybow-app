import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'device.dart' show settingsChannel;
import 'semantics_id.dart';
import 'snack_message.dart';

/// How long a message with a button shows by touch before it goes by itself
/// (decision 142, F-UNDO-1): two lines read, then a thumb's reach or a
/// switch's scan to its button.
const actionSnackFor = Duration(seconds: 8);

/// The settings channel's method (PiggybowActivity.kt): how long
/// Android's "Time to take action" asks a message with a button to stay, for
/// ours.
const actionTimeoutMethod = 'actionTimeout';

/// How long a message with a button shows by touch on this phone:
/// [actionSnackFor], or longer when Android's "Time to take action"
/// (Accessibility settings, Android 10 and later) asks for more, which is
/// how Switch Access and Voice Access users get their time. An iPhone has no
/// such setting; no answer, or a failed one, is [actionSnackFor] too.
Future<Duration> actionSnackTime() async {
  if (defaultTargetPlatform != TargetPlatform.android) return actionSnackFor;
  try {
    final ms = await const MethodChannel(
      settingsChannel,
    ).invokeMethod<int>(actionTimeoutMethod, actionSnackFor.inMilliseconds);
    if (ms == null) return actionSnackFor;
    return Duration(
      milliseconds: math.max(ms, actionSnackFor.inMilliseconds),
    );
  } on Object {
    return actionSnackFor;
  }
}

/// Whether the phone is used by keys now (a keyboard, a D-pad, a mouse):
/// Flutter shows focus rings from a key on, until the next touch.
bool usedByKeys() =>
    FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

/// Where the focus goes once a message with a button closes, when it took
/// the focus (after a key): by its button, or by Escape. Ids are [TestId]s'.
/// The first one on screen wins; with none, the screen's own Add.
class ActionSnackFocus {
  const ActionSnackFocus({
    this.used = const [],
    this.back,
    this.otherwise = const [],
  });

  /// After its button: what came back (Undo's row), first.
  final List<String> used;

  /// The control the action started from (the Add button that opened the
  /// sheet, a row still there), next, while it's still on screen.
  final FocusNode? back;

  /// Then these: the row now in a removed one's place, then the one above.
  final List<String> otherwise;
}

/// Each screen's own Add, the focus's last place when nothing else is left
/// (an emptied list): the first of these on the screen.
const _screenAdds = [
  'tl-empty-add',
  'tl-add',
  'goal-add-savings',
  'wants-add',
  'home-add',
];

/// [lines] with [action] under them on [messenger], in place of what it
/// showed: Undo, or the round-up offer's Save (decision 142, F-UNDO-1).
///
/// By touch, it goes by itself after [actionSnackFor], or the longer time
/// [actionSnackTime] answers, without waiting for it. After a key it
/// stays, with the focus on its button: Enter uses it, Escape closes it, and
/// Tab out of it closes it too, so it never covers what the focus moves to;
/// the focus then goes where [focusAfter] says (not after Tab: it's already
/// where Tab took it). With a screen reader on, it stays until it's used or
/// closed, and the focus stays where it was, as before.
Future<ScaffoldFeatureController<SnackBar, SnackBarClosedReason>?>
showActionSnack(
  ScaffoldMessengerState messenger, {
  required List<String> lines,
  required String action,
  required FutureOr<void> Function() onAction,
  String? actionId,
  Key? key,
  ActionSnackFocus focusAfter = const ActionSnackFocus(),
}) async {
  if (!messenger.mounted) return null;
  final readAloud = MediaQuery.accessibleNavigationOf(messenger.context);
  final keys = !readAloud && usedByKeys();
  final stays = readAloud || keys;
  messenger.hideCurrentSnackBar();
  // Shown at once, never waiting on the phone: by touch it closes after
  // [actionSnackFor], or later once the phone's own time comes back longer
  // (SnackMessage.closeAtLeast).
  return messenger.showSnackBar(
    SnackBar(
      duration: actionSnackFor,
      // Its own clock closes it (SnackMessage), never the snack bar's: that
      // one can't grow, and it wouldn't start on every phone.
      persist: true,
      // The message at full width, its button on its own row under it.
      content: SnackMessage(
        key: key,
        lines: lines,
        action: action,
        actionId: actionId,
        onAction: () => unawaited(Future.sync(onAction)),
        closeAfter: stays ? null : actionSnackFor,
        closeAtLeast: stays ? null : actionSnackTime(),
        takeFocus: keys,
        onFocusLeft: (screen, {required used}) =>
            unawaited(_focusAfter(screen, focusAfter, used: used)),
      ),
    ),
  );
}

/// The focus, once the message that had it has closed: the first of [to]'s
/// places on [screen] (the route's own content), else its Add. After Undo,
/// what came back can take a few frames to show (the journal reads it
/// back), so each frame looks again for half a second before going on.
Future<void> _focusAfter(
  BuildContext? screen,
  ActionSnackFocus to, {
  required bool used,
}) async {
  if (screen == null) return;
  const frames = 30;
  for (var frame = 0; frame < frames; frame++) {
    await WidgetsBinding.instance.endOfFrame;
    if (!screen.mounted) return;
    FocusNode? node;
    if (used) node = _firstOn(screen, to.used);
    if (node == null && used && to.used.isNotEmpty && frame < frames - 1) {
      continue;
    }
    final back = to.back;
    if (node == null && back != null && _on(screen, back)) node = back;
    node ??= _firstOn(screen, to.otherwise) ?? _firstOn(screen, _screenAdds);
    node?.requestFocus();
    return;
  }
}

/// Whether [node]'s control is on [screen].
bool _on(BuildContext screen, FocusNode node) {
  final at = node.context;
  if (at == null || !at.mounted || !node.canRequestFocus) return false;
  if (at == screen) return true;
  var inside = false;
  at.visitAncestorElements((e) {
    inside = e == screen;
    return !inside;
  });
  return inside;
}

/// The focus of the first of [ids] on [screen]: its [TestId]'s first
/// [Focus] (a row's InkWell, a button's).
FocusNode? _firstOn(BuildContext screen, List<String> ids) {
  for (final id in ids) {
    final node = _focusOf(screen, id);
    final at = node?.context;
    if (node == null || at == null || !node.canRequestFocus) continue;
    // Never a control on a screen under another.
    if (ModalRoute.of(at)?.isCurrent == false) continue;
    return node;
  }
  return null;
}

FocusNode? _focusOf(BuildContext screen, String id) {
  FocusNode? found;
  void look(Element e) {
    if (found != null) return;
    final w = e.widget;
    if (w is TestId && w.id == id) {
      found = _firstFocusUnder(e);
      return;
    }
    e.visitChildren(look);
  }

  screen.visitChildElements(look);
  return found;
}

FocusNode? _firstFocusUnder(Element top) {
  FocusNode? node;
  void look(Element e) {
    if (node != null) return;
    if (e.widget is Focus) {
      e.visitChildren(
        (child) => node ??= Focus.maybeOf(child, createDependency: false),
      );
      return;
    }
    e.visitChildren(look);
  }

  top.visitChildren(look);
  return node;
}

/// The row on [context]'s screen whose [TestId] ends with "-[key]" (a
/// Timeline row, a goal's save), and the ones of its kind just below and
/// above it, in their order on screen: where the focus goes once that row
/// is gone. Nulls when it isn't on screen.
({String? row, String? below, String? above}) rowsAround(
  BuildContext context,
  String key,
) {
  const none = (row: null, below: null, above: null);
  final screen = ModalRoute.of(context)?.subtreeContext;
  if (screen == null) return none;
  final ids = <String>[];
  void look(Element e) {
    final w = e.widget;
    if (w is TestId) ids.add(w.id);
    e.visitChildren(look);
  }

  screen.visitChildElements(look);
  final row = ids.where((id) => id.endsWith('-$key')).firstOrNull;
  if (row == null) return none;
  final kind = row.substring(0, row.length - key.length);
  final rows = [
    for (final id in ids)
      if (id.startsWith(kind)) id,
  ];
  final at = rows.indexOf(row);
  return (
    row: row,
    below: at + 1 < rows.length ? rows[at + 1] : null,
    above: at > 0 ? rows[at - 1] : null,
  );
}
