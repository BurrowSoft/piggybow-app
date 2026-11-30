import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/backup/backup_snapshot.dart';
import 'package:piggybow/core/app_lock.dart' show MemorySecretStore;
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/data/models.dart' show ReminderTime;
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/suggestions/suggestion.dart';
import 'package:piggybow/suggestions/suggestions.dart';
import 'package:piggybow/tips/tips_endpoint.dart';

import 'suggestions_test.dart' show FakeServer;

/// The suggestions in a backup file: a read-only copy of this install's and
/// of any an earlier restore brought, each once; restored, they show for
/// reading only (no delete, no dot), and this phone's own stay its own.
void main() {
  final clock = Clock(fixed: DateTime.utc(2026, 12, 2, 2));
  const prefs = PrefsSnapshot(
    localeCode: 'en',
    appearance: 'light',
    palette: null,
    reminderTime: ReminderTime(21, 0),
    reminderWasOn: false,
  );

  Suggestion s(String id, {int day = 1, String? reply, bool seen = true}) => Suggestion(
    id: id,
    body: 'Idea $id',
    createdAt: DateTime.utc(2026, 11, day, 3),
    reply: reply,
    repliedAt: reply == null ? null : DateTime.utc(2026, 11, day, 9),
    seen: seen,
  );

  Future<JournalStore> journal() async {
    final j = await JournalStore.inMemory(clock: clock);
    addTearDown(j.close);
    return j;
  }

  /// [snapshot] through a backup's JSON and back, checked as a restore does.
  JournalSnapshot travelled(JournalSnapshot snapshot) => JournalStore.checkSnapshot(
    BackupSnapshot.fromJson(
      jsonDecode(jsonEncode(BackupSnapshot(journal: snapshot, prefs: prefs).toJson())),
    ).journal,
  );

  test("a backup carries this install's and the kept ones, each once, as "
      'read-only copies', () async {
    final j = await journal();
    await j.setSuggestions([s('a', day: 3, reply: 'Hi!', seen: false), s('b', day: 2)]);
    await j.setKeptSuggestions([s('b', day: 2), s('old', day: 1)]);
    final snap = await j.snapshot();
    expect(snap.settings.containsKey('suggestions'), isFalse, reason: 'this install stays');
    final kept = Suggestion.listFromJson(snap.settings['suggestions_kept'])!;
    expect([for (final k in kept) k.id], ['a', 'b', 'old']);
    expect(kept.first.reply, 'Hi!');
    expect(kept.every((k) => k.seen), isTrue, reason: 'no dot after a restore');
  });

  test('none: no suggestions in the file at all', () async {
    final j = await journal();
    expect((await j.snapshot()).settings.containsKey('suggestions_kept'), isFalse);
  });

  test("restored: the file's copy is kept read-only, and this phone's own "
      'suggestions stay its own', () async {
    final from = await journal();
    await from.setSuggestions([s('a', reply: 'Hi!')]);
    final to = await journal();
    await to.setSuggestions([s('mine', day: 5)]);
    await to.replaceWith(travelled(await from.snapshot()));
    expect([for (final k in await to.keptSuggestions()) k.id], ['a']);
    expect([for (final k in await to.suggestions()) k.id], ['mine']);

    // The client shows them apart: this phone's can be deleted, the
    // restored ones can't, and only this phone's can bring a dot.
    final store = MemorySecretStore()
      ..values[SuggestionsService.sessionKey] = jsonEncode({
        'access': 'a',
        'refresh': 'r',
        'expires_at': '2027-01-01T00:00:00.000Z',
      });
    final client = SuggestionsService(
      endpoint: TipsEndpoint(
        base: Uri.parse('https://project.example.test'),
        publishableKey: 'k',
        region: '',
      ),
      http: FakeServer()..offline = true,
      store: store,
      journal: to,
      clock: clock,
      plusActive: () => false,
    );
    await client.load();
    expect([for (final k in client.items.value) k.id], ['mine']);
    expect([for (final k in client.kept.value) k.id], ['a']);
    expect(client.replyWaiting.value, isFalse);
    // A restored one isn't this install's: delete does nothing.
    await client.delete('a');
    expect([for (final k in client.kept.value) k.id], ['a']);
    expect(store.values.containsKey(SuggestionsService.deletesKey), isFalse);
  });

  test('a copy this build would never write is no backup', () {
    for (final bad in <Object?>[
      'text',
      [
        {'id': 'x'},
      ],
      [
        {'id': 'x', 'body': '', 'created_at': '2026-11-01T00:00:00Z'},
      ],
      [
        {'id': 'x', 'body': 'y' * (Suggestion.maxBody + 1), 'created_at': '2026-11-01T00:00:00Z'},
      ],
      [
        {'id': 'x', 'body': 'ok', 'created_at': '2026-11-01T00:00:00Z', 'reply': 3},
      ],
      [for (var i = 0; i <= Suggestion.maxKept; i++) s('$i').toJson()],
    ]) {
      expect(
        () => JournalStore.checkSnapshot(
          JournalSnapshot(entries: const {}, goals: const {}, settings: {'suggestions_kept': bad}),
        ),
        throwsFormatException,
        reason: '$bad',
      );
    }
  });
}
