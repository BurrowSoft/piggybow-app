import 'package:flutter/widgets.dart' show StringCharacters;

import 'entry.dart';

/// Feature 29, note suggestions: at most this many chips under the sheet's
/// note while it's typed.
const noteSuggestionsMax = 3;

/// They show once this many characters (as a person counts them) are typed:
/// one alone would match too much, and change at every key.
const noteSuggestionsFrom = 2;

/// Up to [limit] past notes that start the way [typed] does, in any case:
/// first the notes of entries like the one being written (a spend in
/// [categoryId], built-in or your own, or any spend while none is picked; a
/// save, for a save), then the others, each group newest first (by when
/// each was added). Each note once, in any case, and never the text already
/// typed, nor the note of the entry being edited ([editing], its id).
/// Nothing until [typed] has [noteSuggestionsFrom] characters, spaces before
/// it aside. From the journal on the phone only.
List<String> noteSuggestions(
  Iterable<Entry> entries, {
  required String typed,
  required EntryType type,
  String? categoryId,
  String? editing,
  int limit = noteSuggestionsMax,
}) {
  final start = typed.trimLeft();
  if (start.characters.length < noteSuggestionsFrom) return const [];
  final prefix = start.toLowerCase();
  bool alike(Entry e) =>
      e.type == type &&
      (type != EntryType.spent ||
          categoryId == null ||
          e.categoryId == categoryId);
  final matches = [
    for (final e in entries)
      if (e.id != editing && e.note.trim().toLowerCase().startsWith(prefix)) e,
  ]..sort((a, b) {
      final group = (alike(a) ? 0 : 1).compareTo(alike(b) ? 0 : 1);
      return group != 0 ? group : b.createdAt.compareTo(a.createdAt);
    });
  final seen = {typed.trim().toLowerCase()};
  final notes = <String>[];
  for (final e in matches) {
    if (notes.length == limit) break;
    final note = e.note.trim();
    if (seen.add(note.toLowerCase())) notes.add(note);
  }
  return notes;
}
