import 'dart:async';

import 'package:flutter/material.dart';

import 'snack_message.dart';

/// The settings channel's method (MainActivity.kt) for Android's "Time to
/// take action".
const actionTimeoutMethod = 'actionTimeout';

/// Where the focus goes once a message with a button has closed, after a
/// key: ids of [TestId]s.
class ActionSnackFocus {
  const ActionSnackFocus({
    this.used = const [],
    this.otherwise = const [],
    this.back,
  });

  /// After its button: the first of these on screen.
  final List<String> used;

  /// Otherwise: the first of these on screen.
  final List<String> otherwise;

  /// The control the action started from.
  final FocusNode? back;
}

/// RED STUB (F-UNDO-1): today's behaviour, for the tests to fail on.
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
  messenger.hideCurrentSnackBar();
  return messenger.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 5),
      persist: MediaQuery.accessibleNavigationOf(messenger.context),
      content: SnackMessage(
        key: key,
        lines: lines,
        action: action,
        actionId: actionId,
        onAction: () => unawaited(Future.sync(onAction)),
        closeAfter: const Duration(seconds: 5),
      ),
    ),
  );
}
