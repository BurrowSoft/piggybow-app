// Feature 43: at a start, the entry sheet a photo pick left when Android
// closed the app (EntryDraft), with the camera's photo when the picker kept
// one, for HomeShell to open again.

import 'entry_draft.dart';
import 'journal_store.dart';
import 'receipt_picker.dart';

/// The draft to open again, or null; the picker's leftovers are swept as at
/// every start, whatever happens here (main.dart).
///
/// The camera's photo the picker kept (its lost data, Android only) is made
/// into the app's copy as a pick makes it, and becomes the draft's photo.
/// The draft is marked first: a photo whose copy closed the app (a full
/// camera photo decoded on a phone short of memory) is never tried again,
/// and the draft then comes back without it.
Future<EntryDraft?> restoreDraft({
  required JournalStore journal,
  ReceiptPicker? picker,
}) async {
  EntryDraft? draft;
  try {
    draft = await journal.pendingDraft();
    if (draft != null && picker != null && !draft.recoverTried) {
      draft = draft.tried();
      await journal.saveDraft(draft);
      if (await picker.recoverLost() case ReceiptPicked(:final jpeg)) {
        draft = draft.withPhoto(await journal.savePhoto(jpeg));
        await journal.saveDraft(draft);
      }
    }
  } on Object {
    // What was read comes back; a photo that couldn't be kept doesn't.
  } finally {
    await picker?.sweep();
  }
  return draft;
}
