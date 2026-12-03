import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/wants/want.dart';

import 'helpers.dart' show testClock;

/// The wait list on disk (feature 35): a want Remove took off, and kept off,
/// is still gone once the journal is closed and opened again (as after a
/// relaunch); one put back with Undo is still there, as it was.
void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('wants_persist_test');
  });

  tearDown(() async {
    if (root.existsSync()) await root.delete(recursive: true);
  });

  /// The journal in [root], opened for [use] and closed after it.
  Future<T> withJournal<T>(Future<T> Function(JournalStore store) use) async {
    final store = await JournalStore.openIn(root, clock: testClock);
    try {
      return await use(store);
    } finally {
      await store.close();
    }
  }

  Future<Want> want(JournalStore store, String name) => store.addWant(
    name: name,
    amountMinor: 120000,
    currency: 'THB',
    waitDays: 1,
    today: '2026-10-02',
  );

  test('a Remove kept: still gone once the journal is opened again', () async {
    final (kept, gone) = await withJournal((store) async {
      final kept = await want(store, 'Desk lamp');
      final gone = await want(store, 'Boots');
      expect(await store.removeWant(gone.id), gone);
      return (kept, gone);
    });
    await withJournal((store) async {
      expect(await store.wants(), [kept]);
      expect(await store.want(gone.id), isNull);
    });
  });

  test('a Remove undone: back once the journal is opened again, as it was', () async {
    final boots = await withJournal((store) async {
      final boots = await want(store, 'Boots');
      final removed = await store.removeWant(boots.id);
      await store.restoreWant(removed!);
      return boots;
    });
    await withJournal((store) async {
      expect(await store.wants(), [boots]);
    });
  });
}
