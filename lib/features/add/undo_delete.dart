import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/action_snack.dart';
import '../../core/services.dart';
import '../../journal/journal_store.dart';
import '../../l10n/gen/app_localizations.dart';

/// What an edit sheet answers when its entry was deleted: the screen it was
/// opened from says "Deleted.", with Undo ([sayDeleted]).
class EntryDeleted {
  const EntryDeleted(this.id, {this.stillRepeats = false});

  /// The entry's id: Undo puts back the journal's own record of it.
  final String id;

  /// It belongs to a repeat that still runs: deleting it doesn't stop that.
  final bool stillRepeats;
}

/// "Deleted." on [messenger] (the screen the sheet was opened from), in
/// place of what it was saying, with Undo (showActionSnack: by touch for
/// [actionSnackTime]; after a key, or with TalkBack or VoiceOver on, until
/// it's used or closed, and after a key the focus then goes where
/// [focusAfter] says). Undo puts the entry back exactly as it was
/// ([JournalStore.restoreEntry]): Delete asks nothing first, as Undo is
/// there. For an entry of a repeat that still runs, a line under it says the
/// repeat goes on, and where to stop it.
void sayDeleted(
  AppServices services,
  EntryDeleted deleted, {
  required ScaffoldMessengerState? messenger,
  required AppLocalizations l10n,
  ActionSnackFocus focusAfter = const ActionSnackFocus(),
}) {
  final shown = messenger;
  if (shown == null || !shown.mounted) return;
  unawaited(_say(services, deleted, shown, l10n, focusAfter));
}

Future<void> _say(
  AppServices services,
  EntryDeleted deleted,
  ScaffoldMessengerState shown,
  AppLocalizations l10n,
  ActionSnackFocus focusAfter,
) async {
  final controller = await showActionSnack(
    shown,
    lines: [l10n.entryDeleted, if (deleted.stillRepeats) l10n.repeatDeleteNote],
    action: l10n.undo,
    onAction: () => _putBack(services, deleted.id, shown, l10n),
    focusAfter: focusAfter,
  );
  if (controller == null) return;
  // Once the message has closed (its time up, Undo used, swiped away, or
  // replaced by the next one), the deleted record goes: Undo is gone too.
  await controller.closed;
  await services.journal.forgetDeleted(deleted.id);
}

/// Undo: the entry back as it was. Money taken out of a goal that holds
/// less than it now stays out, and the screen says why; any other failure
/// is said, and reported.
Future<void> _putBack(
  AppServices services,
  String id,
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
) async {
  final String said;
  try {
    await services.journal.restoreEntry(id);
    return;
  } on TakeOutTooLarge {
    said = l10n.takeOutTooMuch;
  } on Object catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(exception: error, stack: stack, library: 'undo'),
    );
    said = l10n.errGeneric;
  }
  if (messenger.mounted) {
    messenger.showSnackBar(SnackBar(content: Text(said)));
  }
}
