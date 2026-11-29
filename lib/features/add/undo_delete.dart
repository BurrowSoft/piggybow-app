import 'package:flutter/material.dart';

import '../../core/services.dart';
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
  final title = Text(l10n.entryDeleted);
  shown
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: undoDeleteFor,
        persist: MediaQuery.accessibleNavigationOf(shown.context),
        // With the repeat's line, Undo takes its own row under the words,
        // so they get the full width at any text size.
        actionOverflowThreshold: deleted.stillRepeats ? 0 : 0.25,
        content: deleted.stillRepeats
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title,
                  const SizedBox(height: 4),
                  // Plain text: with Undo on its own row it has the full
                  // width, and every word fits whole at any size.
                  Text(l10n.repeatDeleteNote),
                ],
              )
            : title,
        action: SnackBarAction(
          label: l10n.undo,
          onPressed: () => _putBack(services, deleted.id, shown, l10n),
        ),
      ),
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
