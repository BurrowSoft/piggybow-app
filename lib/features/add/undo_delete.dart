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
  void undo() => _putBack(services, deleted.id, shown, l10n);
  shown
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: undoDeleteFor,
        persist: MediaQuery.accessibleNavigationOf(shown.context),
        // With the repeat's line, Undo is part of the message, on its own
        // row under the words: a snack bar's own action, once it moves under
        // the message, still keeps 40% of the row beside it empty, and the
        // words would wrap at 60% of the width.
        content: deleted.stillRepeats
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  title,
                  const SizedBox(height: 4),
                  Text(l10n.repeatDeleteNote),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: _UndoButton(
                      label: l10n.undo,
                      onPressed: () {
                        shown.hideCurrentSnackBar();
                        undo();
                      },
                    ),
                  ),
                ],
              )
            : title,
        action: deleted.stillRepeats
            ? null
            : SnackBarAction(label: l10n.undo, onPressed: undo),
      ),
    );
}

/// Undo inside a snack bar's message, in the colour a snack bar gives its
/// own action.
class _UndoButton extends StatelessWidget {
  const _UndoButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextButton(
      style: TextButton.styleFrom(
        foregroundColor:
            theme.snackBarTheme.actionTextColor ??
            theme.colorScheme.inversePrimary,
      ),
      onPressed: onPressed,
      child: Text(label),
    );
  }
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
