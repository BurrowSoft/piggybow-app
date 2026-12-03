import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/money/money.dart' show maxAmountMinor;
import 'package:piggybow/wants/want.dart';

/// The wait list in the journal (feature 35): a want waits a day or a week,
/// then asks; "Ask me tomorrow" moves only the day it asks; "Let it go" and
/// "Yes, add it" answer it once, with the day; Remove takes it off for good,
/// with Undo; Delete everything empties it.
void main() {
  late MovableClock clock;
  late JournalStore store;
  var ids = 0;
  var heard = 0;

  setUp(() async {
    ids = 0;
    heard = 0;
    clock = MovableClock(DateTime.utc(2026, 10, 2, 2));
    store = await JournalStore.inMemory(clock: clock, newId: () => 'w${++ids}');
    store.addListener(() => heard++);
  });

  tearDown(() => store.close());

  Future<Want> headphones({int wait = 1, int? amount = 249000}) =>
      store.addWant(
        name: '  New headphones ',
        amountMinor: amount,
        currency: 'THB',
        waitDays: wait,
        today: '2026-10-02',
      );

  test('added: trimmed, waiting, asking a day or a week later', () async {
    final day = await headphones();
    expect(day.name, 'New headphones');
    expect(day.amountMinor, 249000);
    expect(day.currency, 'THB');
    expect(day.status, WantStatus.waiting);
    expect((day.addedOn, day.dueOn), ('2026-10-02', '2026-10-03'));
    expect(day.decidedOn, isNull);
    expect(day.createdAt, clock.nowUtc());

    final week = await headphones(wait: 7, amount: null);
    expect(week.amountMinor, isNull, reason: 'the amount is optional');
    expect(week.dueOn, '2026-10-09');

    // A week across the end of a month, and of a year.
    final late = await store.addWant(
      name: 'Boots',
      currency: 'THB',
      waitDays: 7,
      today: '2026-12-28',
    );
    expect(late.dueOn, '2027-01-04');

    expect([for (final w in await store.wants()) w.id], [day.id, week.id, late.id]);
    expect(heard, 3, reason: 'listeners hear every write');
  });

  test('due on its day, not before; then still due until answered', () async {
    final w = await headphones();
    expect(w.dueBy('2026-10-02'), isFalse);
    expect(w.dueBy('2026-10-03'), isTrue);
    expect(w.dueBy('2026-10-20'), isTrue);
  });

  test('refused: an empty or long name, an amount not above 0 or too big, '
      'another wait, a currency this build lacks', () async {
    final fortyOne = 'x' * 41;
    final forty = '🐷' * 40;
    for (final (name, amount, currency, wait) in [
      ('   ', null, 'THB', 1),
      (fortyOne, null, 'THB', 1),
      ('Shoes', 0, 'THB', 1),
      ('Shoes', -5, 'THB', 1),
      ('Shoes', maxAmountMinor + 1, 'THB', 1),
      ('Shoes', null, 'THB', 3),
      ('Shoes', null, 'XXX', 1),
    ]) {
      await expectLater(
        store.addWant(
          name: name,
          amountMinor: amount,
          currency: currency,
          waitDays: wait,
          today: '2026-10-02',
        ),
        throwsArgumentError,
        reason: '$name $amount $currency $wait',
      );
    }
    expect(await store.wants(), isEmpty);
    // 40 characters as the person sees them: emoji count once each.
    final pigs = await store.addWant(
      name: forty,
      currency: 'THB',
      waitDays: 1,
      today: '2026-10-02',
    );
    expect(pigs.name, forty);
  });

  test('"Ask me tomorrow": only the day it asks moves', () async {
    final w = await headphones();
    clock.now = clock.now.add(const Duration(days: 3));
    expect(await store.askWantTomorrow(w.id, today: '2026-10-05'), isTrue);
    final later = (await store.want(w.id))!;
    expect(later.dueOn, '2026-10-06');
    expect(later.status, WantStatus.waiting);
    expect(later.decidedOn, isNull);
    expect(later.dueBy('2026-10-05'), isFalse);
    expect(later.updatedAt, clock.nowUtc());
  });

  test('"Let it go": answered once, on its day', () async {
    final w = await headphones();
    expect(await store.letWantGo(w.id, today: '2026-10-03'), isTrue);
    final gone = (await store.want(w.id))!;
    expect(gone.status, WantStatus.letGo);
    expect(gone.decidedOn, '2026-10-03');
    expect(gone.entryId, isNull);
    expect(gone.dueBy('2026-10-04'), isFalse, reason: 'never asks again');

    // Answered already: nothing changes.
    expect(await store.letWantGo(w.id, today: '2026-10-04'), isFalse);
    expect(await store.askWantTomorrow(w.id, today: '2026-10-04'), isFalse);
    expect(
      await store.wantAdded(w.id, entryId: 'e9', today: '2026-10-04'),
      isFalse,
    );
    expect(await store.want(w.id), gone);
    // Nor one that isn't there.
    expect(await store.letWantGo('nope', today: '2026-10-04'), isFalse);
  });

  test('"Yes, add it": the saved spend answers it', () async {
    final w = await headphones();
    final spend = await store.addEntry(
      type: EntryType.spent,
      amountMinor: 249000,
      currency: 'THB',
      localDate: '2026-10-03',
      category: SpendCategory.shopping,
      note: w.name,
    );
    expect(
      await store.wantAdded(w.id, entryId: spend.id, today: '2026-10-03'),
      isTrue,
    );
    final added = (await store.want(w.id))!;
    expect(added.status, WantStatus.added);
    expect(added.entryId, spend.id);
    expect(added.decidedOn, '2026-10-03');
  });

  test('Remove: off the list for good, and Undo puts it back as it was', () async {
    final w = await headphones();
    final removed = await store.removeWant(w.id);
    expect(removed, w);
    expect(await store.wants(), isEmpty);
    expect(await store.removeWant(w.id), isNull, reason: 'already gone');

    await store.restoreWant(removed!);
    expect(await store.wants(), [w]);
  });

  test('a want is something noted: the journal isn\'t blank', () async {
    expect(await store.isBlank(), isTrue);
    await headphones();
    expect(await store.isBlank(), isFalse);
  });

  test('Delete everything empties the list', () async {
    await headphones();
    final w = await headphones(wait: 7);
    await store.letWantGo(w.id, today: '2026-10-03');
    await store.wipe();
    expect(await store.wants(), isEmpty);
  });

  test('a record it never writes reads as none', () {
    final good = Want(
      id: 'w1',
      name: 'Boots',
      currency: 'THB',
      waitDays: 1,
      addedOn: '2026-10-02',
      dueOn: '2026-10-03',
      createdAt: DateTime.utc(2026, 10, 2),
      updatedAt: DateTime.utc(2026, 10, 2),
    );
    expect(Want.fromMap('w1', good.toMap()), good);
    Map<String, Object?> edited(void Function(Map<String, Object?>) f) {
      final m = good.toMap();
      f(m);
      return m;
    }

    for (final (why, m) in [
      ('no name', edited((m) => m['name'] = '')),
      ('a name with spaces around', edited((m) => m['name'] = ' Boots')),
      ('an amount of 0', edited((m) => m['amount_minor'] = 0)),
      ('a wait of 3', edited((m) => m['wait_days'] = 3)),
      ('a date that isn\'t one', edited((m) => m['due_on'] = '2026-02-30')),
      ('due before it was added', edited((m) => m['due_on'] = '2026-10-01')),
      ('an unknown status', edited((m) => m['status'] = 'maybe')),
      ('waiting with an answer day', edited((m) => m['decided_on'] = '2026-10-03')),
      ('let go without its day', edited((m) => m['status'] = 'let_go')),
      (
        'added without its spend',
        edited((m) => m
          ..['status'] = 'added'
          ..['decided_on'] = '2026-10-03'),
      ),
    ]) {
      expect(Want.fromMap('w1', m), isNull, reason: why);
    }
    expect(Want.fromMap('', good.toMap()), isNull, reason: 'no id');
  });
}

class MovableClock extends Clock {
  MovableClock(this.now);

  DateTime now;

  @override
  DateTime nowUtc() => now;
}
