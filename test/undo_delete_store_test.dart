import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/money/rate.dart';
import 'package:piggybow/repeat/repeat.dart';

import 'helpers.dart' show MovableClock;

/// Undo after delete (feature 26), in the store: a deleted entry comes back
/// as the very record it was, id, day, times, repeat and rate included, and
/// only into the journal it was deleted from. The goal and take-out rules
/// still hold: a save goes back to its own goal as it was, an active goal
/// stamps what it fills in, and money taken out comes back only while its
/// goal still has that much.
void main() {
  late MovableClock clock;
  late JournalStore store;
  var ids = 0;

  setUp(() async {
    ids = 0;
    clock = MovableClock(DateTime.utc(2026, 10, 1, 2));
    store = await JournalStore.inMemory(clock: clock, newId: () => 'e${++ids}');
    await store.setCurrency('THB');
  });

  tearDown(() => store.close());

  void later() => clock.now = clock.now.add(const Duration(hours: 1));

  Goal bike({int target = 100000}) => Goal(
    id: 'g1',
    name: 'Bike',
    targetMinor: target,
    createdAt: DateTime.utc(2026, 9),
    updatedAt: DateTime.utc(2026, 9),
  );

  Future<Goal> g1() async => (await store.goal('g1'))!;
  Future<int> progress() async => store.goalProgress(await g1());

  Future<Entry> save(int minor) => store.addEntry(
    type: EntryType.saved,
    amountMinor: minor,
    currency: 'THB',
    localDate: '2026-09-30',
  );

  /// The entry's record as the store holds it (a backup's view of it).
  Future<Map<String, Object?>?> record(String id) async =>
      (await store.snapshot()).entries[id];

  test('deleted, then put back: the same record, its times, rate and note '
      'as they were; the listeners hear it', () async {
    final eur = parseRate('39.12', RateDirection.toHome, mark: '.').rate!;
    final added = await store.addEntry(
      type: EntryType.spent,
      amountMinor: 1234,
      currency: 'EUR',
      localDate: '2026-09-28',
      category: SpendCategory.food,
      feeling: Feeling.worthIt,
      note: 'Crepes',
      rate: eur,
    );
    later();
    final before = await store.updateEntry(added.copyWith(note: 'Crepes by the river'));
    expect(before.updatedAt, isNot(before.createdAt), reason: 'edited later');
    final raw = await record(before.id);
    later();
    await store.deleteEntry(before.id);
    expect(await store.entry(before.id), isNull);
    // Another rate typed for EUR meanwhile: Undo doesn't make the old one
    // the last again.
    final other = parseRate('40', RateDirection.toHome, mark: '.').rate!;
    await store.addEntry(
      type: EntryType.spent,
      amountMinor: 100,
      currency: 'EUR',
      localDate: '2026-10-01',
      category: SpendCategory.food,
      rate: other,
    );
    later();
    var heard = 0;
    store.addListener(() => heard++);
    final back = await store.restoreEntry(before.id);
    expect(back, before);
    expect(await store.entry(before.id), before);
    expect(await record(before.id), raw, reason: 'the record itself');
    expect((back.createdAt, back.updatedAt), (before.createdAt, before.updatedAt));
    expect((back.rate, back.convertedMinor), (eur, before.convertedMinor));
    expect(await store.lastRate('EUR'), other);
    expect(heard, 1);
  });

  test('only what was deleted here comes back, and once', () async {
    final e = await save(500);
    await expectLater(store.restoreEntry(e.id), throwsStateError, reason: 'never deleted');
    await expectLater(store.restoreEntry('nope'), throwsStateError);
    await store.deleteEntry(e.id);
    await store.restoreEntry(e.id);
    await expectLater(store.restoreEntry(e.id), throwsStateError, reason: 'back already');
    expect(await store.entries(), [e]);
  });

  test('nothing comes back into a journal restored from a file, or after '
      'Delete everything', () async {
    final a = await save(500);
    final b = await save(700);
    await store.deleteEntry(a.id);
    // The journal as a backup holds it (b only), put back in its place.
    await store.replaceWith(await store.snapshot());
    await expectLater(store.restoreEntry(a.id), throwsStateError);
    expect(await store.entries(), [b]);
    await store.deleteEntry(b.id);
    await store.wipe();
    await expectLater(store.restoreEntry(b.id), throwsStateError);
    expect(await store.entries(), isEmpty);
  });

  test("an entry a repeat added comes back under its own id, so the repeat "
      "doesn't add its day again", () async {
    await store.addEntry(
      type: EntryType.spent,
      amountMinor: 1200000,
      currency: 'THB',
      localDate: '2026-09-01',
      category: SpendCategory.home,
      note: 'Rent',
      repeat: const RepeatSchedule.monthly(1),
      today: '2026-09-01',
    );
    final october = (await store.catchUpRepeats(today: '2026-10-01')).single;
    expect((october.auto, october.repeatId), (true, 'e1'));
    await store.deleteEntry(october.id);
    expect(await store.catchUpRepeats(today: '2026-10-02'), isEmpty);
    final back = await store.restoreEntry(october.id);
    expect(back, october);
    expect(await store.catchUpRepeats(today: '2026-10-03'), isEmpty);
    expect(
      [for (final e in await store.entries()) e.localDate],
      ['2026-10-01', '2026-09-01'],
      reason: 'one entry for October, the repeat\'s, and the first',
    );
  });

  test('a save goes back to its own goal, or to none, never to the goal a '
      'new save would go to', () async {
    final none = await save(500);
    await store.putGoal(bike());
    final inGoal = await save(1000);
    expect((none.goalId, inGoal.goalId), (null, 'g1'));
    await store.deleteEntry(none.id);
    await store.deleteEntry(inGoal.id);
    expect((await store.restoreEntry(none.id)).goalId, isNull);
    expect((await store.restoreEntry(inGoal.id)).goalId, 'g1');
    expect(await progress(), 1000);
  });

  test('a save of a goal reached since goes back to it: the goal stays '
      'reached, its stamps as they were', () async {
    await store.putGoal(bike(target: 1000));
    final a = await save(600); // 60 %: bands 1 to 3
    await store.deleteEntry(a.id);
    later();
    await save(1000); // reaches it
    final reached = await g1();
    expect(reached.status, GoalStatus.reached);
    later();
    expect((await store.restoreEntry(a.id)).goalId, 'g1');
    final after = await g1();
    expect(after.toMap(), reached.toMap(), reason: 'untouched');
    expect(await progress(), 1600);
  });

  test('a save of a goal ended since goes back to it, and the goal is '
      'untouched', () async {
    await store.putGoal(bike(target: 1000));
    final a = await save(150); // 15 %: no band yet
    await store.deleteEntry(a.id);
    await save(150); // 15 % again
    await store.putGoal((await g1()).copyWith(status: GoalStatus.ended));
    final before = (await g1()).toMap();
    later();
    await store.restoreEntry(a.id); // 30 %: band 1, were the goal active
    expect((await g1()).toMap(), before, reason: 'an ended goal is never stamped');
    expect((await g1()).bandReachedAt, everyElement(isNull));
    expect((await store.entry(a.id))!.goalId, 'g1');
  });

  test('back in an active goal, a save stamps the bands and the reach it '
      'fills in now', () async {
    await store.putGoal(bike(target: 1000));
    final a = await save(500); // 50 %: bands 1 and 2
    final stamped = (await g1()).bandReachedAt;
    await store.deleteEntry(a.id);
    await save(500); // 50 % again: nothing new
    expect((await g1()).bandReachedAt, stamped);
    later();
    await store.restoreEntry(a.id);
    final after = await g1();
    expect(after.status, GoalStatus.reached);
    expect(after.reachedAt, clock.nowUtc());
    expect(after.bandReachedAt.sublist(0, 2), stamped.sublist(0, 2));
    expect(after.bandReachedAt.sublist(2), List.filled(3, clock.nowUtc()));
  });

  test('money taken out comes back only while its goal still has that much',
      () async {
    await store.putGoal(bike());
    final s = await save(1000);
    final w = await store.takeOut(
      goalId: 'g1',
      amountMinor: 600,
      currency: 'THB',
      localDate: '2026-10-01',
      note: 'Tyre',
    );
    await store.deleteEntry(w.id);
    expect(await progress(), 1000);
    // With the take-out gone, the save can be lowered below it.
    final lowered = await store.updateEntry(s.copyWith(amountMinor: 500));
    await expectLater(
      store.restoreEntry(w.id),
      throwsA(isA<TakeOutTooLarge>().having((e) => e.goalId, 'goalId', 'g1')),
    );
    expect(await store.entry(w.id), isNull);
    expect(await progress(), 500);
    // Once the goal has as much again, it can come back, as it was.
    await store.updateEntry(lowered.copyWith(amountMinor: 700));
    expect(await store.restoreEntry(w.id), w);
    expect(await progress(), 100);
  });

  test('a spend in a category of your own comes back in it', () async {
    final tea = CustomCategory(
      id: '${CustomCategory.idPrefix}tea',
      name: 'Bubble tea',
      icon: CategoryIcon.drinks,
      createdAt: DateTime.utc(2026, 9),
    );
    await store.putCustomCategory(tea);
    final e = await store.addEntry(
      type: EntryType.spent,
      amountMinor: 6500,
      currency: 'THB',
      localDate: '2026-09-30',
      customCategory: tea.id,
    );
    await store.deleteEntry(e.id);
    expect(await store.restoreEntry(e.id), e);
    expect((await store.entry(e.id))!.customCategory, tea.id);
  });

  test("a save the goal needs still can't be deleted, so there's nothing to "
      'put back', () async {
    await store.putGoal(bike());
    final s = await save(1000);
    await store.takeOut(
      goalId: 'g1',
      amountMinor: 400,
      currency: 'THB',
      localDate: '2026-10-01',
    );
    await expectLater(store.deleteEntry(s.id), throwsA(isA<LockedByTakeOut>()));
    await expectLater(store.restoreEntry(s.id), throwsStateError);
    expect(await store.entry(s.id), s);
  });
}
