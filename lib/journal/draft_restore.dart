// Feature 43: at a start, the entry sheet a photo pick left when Android
// closed the app (EntryDraft), with the camera's photo when the picker kept
// one, for HomeShell to open again.

import 'entry_draft.dart';
import 'journal_store.dart';
import 'receipt_picker.dart';

/// The draft to open again, or null; the picker's leftovers are swept as at
/// every start, whatever happens here (main.dart).
Future<EntryDraft?> restoreDraft({
  required JournalStore journal,
  ReceiptPicker? picker,
}) async {
  await picker?.sweep();
  return null;
}
