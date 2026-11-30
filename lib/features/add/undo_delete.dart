import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/services.dart';
import '../../core/snack_message.dart';
import '../../journal/journal_store.dart';
import '../../l10n/gen/app_localizations.dart';

/// How long "Deleted." offers Undo.
const undoDeleteFor = Duration(seconds: 5);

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
/// place of what it was saying, with Undo for [undoDeleteFor]; with TalkBack
/// or VoiceOver on, until it's used or closed, since a timed action can't be
/// reached in time with them. Undo puts the entry back exactly as it was
/// ([JournalStore.restoreEntry]): Delete asks nothing first, as Undo is
/// there. For an entry of a repeat that still runs, a line under it says the
/// repeat goes on, and where to stop it.
void sayDeleted(
  AppServices services,
  EntryDeleted deleted, {
  required ScaffoldMessengerState? messenger,
  required AppLocalizations l10n,
}) {
  final shown = messenger;
  if (shown == null || !shown.mounted) return;
  void undo() => _putBack(services, deleted.id, shown, l10n);
  shown.hideCurrentSnackBar();
  final controller = shown.showSnackBar(
      SnackBar(
        duration: undoDeleteFor,
        persist: MediaQuery.accessibleNavigationOf(shown.context),
        // The message at full width, Undo on its own row under it, and its
        // own clock: it closes after [undoDeleteFor] even where the snack
        // bar's timer wouldn't start (SnackMessage).
        content: SnackMessage(
          lines: [
            l10n.entryDeleted,
            if (deleted.stillRepeats) l10n.repeatDeleteNote,
          ],
          action: l10n.undo,
          onAction: undo,
          closeAfter: undoDeleteFor,
        ),
      ),
    );
  // Once the message has closed (its time up, Undo used, swiped away, or
  // replaced by the next one), the deleted record goes: Undo is gone too.
  snackLog('deleted ${deleted.id}: shown');
  unawaited(
    controller.closed.then((reason) {
      snackLog('deleted ${deleted.id}: closed, $reason');
      services.journal.forgetDeleted(deleted.id);
    }),
  );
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
