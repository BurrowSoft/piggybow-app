import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/backup/backup_file.dart';
import 'package:piggybow/backup/backup_native.dart';
import 'package:piggybow/backup/backup_snapshot.dart';
import 'package:piggybow/challenges/challenges.dart';
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/core/local_prefs.dart';
import 'package:piggybow/data/models.dart' show ReminderTime;
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/money/money.dart' show maxAmountMinor;
import 'package:piggybow/money/rate.dart';
import 'package:piggybow/pig/pig_mood.dart' show HappyPick;
import 'package:piggybow/repeat/repeat.dart' show RepeatSchedule;
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_native_backup.dart';

/// Feature 21, what a backup carries: the whole journal comes back exactly,
/// in one transaction or not at all, checked before anything is touched;
/// the lock, the device account and device-only flags never travel; the
/// reminder comes back off.
void main() {
  final clock = Clock(fixed: DateTime.utc(2026, 11, 28, 2));
  const fast = BackupKdf(memoryKiB: 64, iterations: 1, parallelism: 1);
  const prefs = PrefsSnapshot(
    localeCode: 'th',
    appearance: 'dark',
    palette: null,
    reminderTime: ReminderTime(21, 30),
    reminderWasOn: true,
  );
  final stamp = DateTime.utc(2026, 11, 20, 3);

  // The two ways a file is sealed and opened: Dart's, as on
  // Android, and the iPhone's native path, through test/'s stand-in for its
  // channel (helpers/fake_native_backup.dart).
  TestWidgetsFlutterBinding.ensureInitialized();
  Future<Object?> throughDart(Object? data) async => openBackup(
    await sealBackup(data, 'correct horse', kdf: fast),
    'correct horse',
  );
  Future<Object?> throughNative(Object? data) async {
    final dir = Directory.systemTemp.createTempSync('pb_native');
    final fake = FakeNativeBackup(Directory('${dir.path}/backup-work'))
      ..install();
    try {
      final path = '${dir.path}/backup.piggybow';
      await sealBackupNative(
        data,
        'correct horse',
        path,
        channel: FakeNativeBackup.channel,
      );
      final opened = await openBackupNative(
        path,
        'correct horse',
        channel: FakeNativeBackup.channel,
      );
      expect(fake.left, isEmpty, reason: 'no work file left');
      return opened;
    } finally {
      fake.uninstall();
      dir.deleteSync(recursive: true);
    }
  }

  final ways = [('', throughDart), (", on the iPhone's native path", throughNative)];

  late JournalStore store;
  var ids = 0;

  setUp(() async {
    ids = 0;
    store = await JournalStore.inMemory(clock: clock, newId: () => 'e${++ids}');
  });

  tearDown(() => store.close());

  Goal goal(String id, GoalStatus status, {DateTime? reachedAt}) => Goal(
    id: id,
    name: 'Bike $id',
    targetMinor: 100000,
    status: status,
    bandReachedAt: status == GoalStatus.reached
        ? [stamp, stamp, stamp, stamp, stamp]
        : const [null, null, null, null, null],
    reachedAt: reachedAt,
    createdAt: stamp,
    updatedAt: stamp,
  );

  /// A journal with everything a backup carries: spends (Thai, emoji and
  /// longest notes, with and without a feeling, one in your own category,
  /// one in euros), saves to the active goal (a band stamped) and a
  /// take-out, a reached and an ended goal, your own category, a hidden
  /// built-in, a repeat, and every setting.
  Future<void> fill(JournalStore s) async {
    await s.setCurrency('THB');
    await s.setPicks({HappyPick.save, HappyPick.worth});
    await s.setPlanMinor(150000);
    await s.setOnboarded();
    await s.answerReminderOffer();
    await s.setBuiltInHidden(SpendCategory.fun, true);
    // Me → Your pig's switches, and a letter put away (UX, 28 Nov).
    await s.setYesterdayFeelOn(false);
    await s.setLettersOn(false);
    await s.dismissLetter('2026-10');
    // Me → Money's Round-up saves (feature 28), on.
    await s.setRoundUpOn(true);
    await s.putCustomCategory(
      CustomCategory(
        id: 'c:bubble',
        name: 'Bubble tea',
        icon: CategoryIcon.drinks,
        createdAt: stamp,
      ),
    );
    await s.putGoal(goal('g-reached', GoalStatus.reached, reachedAt: stamp));
    await s.markCelebrated('g-reached');
    await s.putGoal(goal('g-ended', GoalStatus.ended));
    await s.putGoal(goal('g-active', GoalStatus.active));
    Future<void> spend(int minor, String note, [Feeling? feeling]) =>
        s.addEntry(
          type: EntryType.spent,
          amountMinor: minor,
          currency: 'THB',
          localDate: '2026-11-27',
          category: SpendCategory.food,
          feeling: feeling,
          note: note,
        );
    await spend(4500, 'ข้าวมันไก่ 🐷', Feeling.worthIt);
    await spend(999999999999, 'x' * maxNoteLength);
    await spend(1, '');
    await s.addEntry(
      type: EntryType.spent,
      amountMinor: 6500,
      currency: 'THB',
      localDate: '2026-11-27',
      customCategory: 'c:bubble',
    );
    await s.addEntry(
      type: EntryType.saved,
      amountMinor: 25000,
      currency: 'THB',
      localDate: '2026-11-28',
    );
    await s.takeOut(
      goalId: 'g-active',
      amountMinor: 5000,
      currency: 'THB',
      localDate: '2026-11-28',
    );
    // Schema 2: a repeat (E) and Home's card for it put away; a spend in
    // euros at its rate (#74), which keeps the last rate.
    await s.addEntry(
      type: EntryType.spent,
      amountMinor: 1200000,
      currency: 'THB',
      localDate: '2026-11-27',
      category: SpendCategory.home,
      note: 'Rent',
      repeat: const RepeatSchedule.monthly(27),
      today: '2026-11-28',
    );
    await s.markRepeatsSeen(const []);
    await s.addEntry(
      type: EntryType.spent,
      amountMinor: 1234,
      currency: 'EUR',
      localDate: '2026-11-27',
      category: SpendCategory.food,
      rate: const Rate(units: 3912, scale: 2, direction: RateDirection.toHome),
    );
    // A day noted "Nothing today" (feature 27): no spend on it.
    await s.markNothingDay('2026-11-26');
    // The gentle milestones checked (feature 31): the first save is in.
    await s.celebrateMilestones(
      show: false,
      today: DateTime(2026, 11, 28),
      zone: 'Asia/Bangkok',
    );
    // Schema 5: the wait list (feature 35), one want waiting, one let go
    // and one answered by a spend. Last, so the ids above stay as they are.
    await s.addWant(
      name: 'New headphones',
      amountMinor: 249000,
      currency: 'THB',
      waitDays: 7,
      today: '2026-11-27',
    );
    final boots = await s.addWant(
      name: 'Boots',
      currency: 'THB',
      waitDays: 1,
      today: '2026-11-26',
    );
    await s.letWantGo(boots.id, today: '2026-11-27');
    final mug = await s.addWant(
      name: 'A mug',
      amountMinor: 35000,
      currency: 'THB',
      waitDays: 1,
      today: '2026-11-26',
    );
    final first = (await s.entries()).first;
    await s.wantAdded(mug.id, entryId: first.id, today: '2026-11-27');
    final scarf = await s.addWant(
      name: 'A scarf',
      currency: 'THB',
      waitDays: 1,
      today: '2026-11-26',
    );
    await s.letWantGo(scarf.id, today: '2026-11-28');
    // Schema 6: a gentle challenge done (three wants waited for) and one on
    // (feature 41).
    await s.startChallenge(ChallengeKind.waitWants, today: '2026-11-20');
    await s.finishChallenge(today: '2026-11-28');
    await s.startChallenge(ChallengeKind.noSpendWeekend, today: '2026-11-28');
    // Schema 7: category plans (feature 37), a built-in's and your own's.
    await s.setCategoryPlan('food', 300000);
    await s.setCategoryPlan('c:bubble', 50000);
  }

  /// Another journal, so a restore has something to replace.
  Future<void> fillOther(JournalStore s) async {
    await s.setCurrency('EUR');
    await s.setPlanMinor(9900);
    await s.putGoal(goal('other', GoalStatus.active));
    await s.addEntry(
      type: EntryType.spent,
      amountMinor: 700,
      currency: 'EUR',
      localDate: '2026-11-01',
      category: SpendCategory.transport,
    );
    // A want of its own, which a restore replaces too.
    await s.addWant(
      name: 'Old want',
      currency: 'EUR',
      waitDays: 1,
      today: '2026-11-01',
    );
  }

  Future<JournalStore> other() async {
    final s = await JournalStore.inMemory(clock: clock);
    addTearDown(s.close);
    await fillOther(s);
    return s;
  }

  Map<String, Object?> plain(JournalSnapshot s) => BackupSnapshot(
    journal: s,
    prefs: prefs,
  ).toJson()['journal']! as Map<String, Object?>;

  group('a restore', () {
    for (final (way, roundTrip) in ways) {
    test('as the backup makes it (photosForBackup), every part of the journal '
        'comes back through a sealed file: only the photos are its own$way', () async {
      await fill(store);
      final before = await store.snapshot();

      /// The journal's parts as a file has them, the photos aside, and no
      /// entry's photo name (photosForBackup drops one whose file is gone).
      Map<String, Object?> parts(JournalSnapshot journal) {
        final asFile = jsonDecode(
          jsonEncode(BackupSnapshot(journal: journal, prefs: prefs).toJson()),
        ) as Map<String, Object?>;
        final kept = asFile['journal']! as Map<String, Object?>
          ..remove('photos');
        for (final entry in (kept['entries']! as Map<String, Object?>).values) {
          (entry! as Map<String, Object?>).remove('photo');
        }
        return kept;
      }

      // Every part filled: a part a later build adds fails here until the
      // test journal fills it, and then below until the backup carries it.
      final expected = parts(before);
      for (final MapEntry(:key, :value) in expected.entries) {
        expect(value, isNotEmpty, reason: key);
      }

      final made = await store.photosForBackup(before);
      final back = BackupSnapshot.fromJson(
        await roundTrip(
          BackupSnapshot(
            journal: made.journal,
            photoFiles: made.photos,
            prefs: prefs,
          ).toJson(),
        ),
      );
      final got = parts(back.journal);
      for (final key in expected.keys) {
        expect(got[key], expected[key], reason: key);
      }
      expect(got.keys.toSet(), expected.keys.toSet());
    });

    test('brings the journal back exactly, through a sealed file$way', () async {
      await fill(store);
      final before = await store.snapshot();
      expect(before.entries, hasLength(8));
      expect(before.goals, hasLength(3));
      expect(before.categories.keys, ['c:bubble']);
      expect(before.repeats, hasLength(1));
      expect(before.wants, hasLength(4), reason: 'the wait list, every status');
      expect(
        before.entries.values.where((e) => e['home_minor'] == 48274),
        hasLength(1),
        reason: 'EUR 12.34 at 39.12, at home',
      );
      expect(
        before.entries.values.where((e) => e['type'] == 'withdraw'),
        hasLength(1),
      );
      expect(before.settings.keys.toSet(), {
        ...JournalStore.travels,
        'celebrated.g-reached',
      }, reason: 'every setting that travels is in the test journal');
      expect(
        before.goals['g-active']!['band_reached_at'],
        isNot(everyElement(isNull)),
        reason: 'the save stamped a band',
      );

      final back = BackupSnapshot.fromJson(
        await roundTrip(BackupSnapshot(journal: before, prefs: prefs).toJson()),
      );
      final target = await other();
      await target.replaceWith(back.journal);

      expect(plain(await target.snapshot()), plain(before));
      expect(back.prefs.localeCode, 'th');
      expect(back.prefs.appearance, 'dark');
      expect(back.prefs.palette, isNull);
    });
    }

    test("the pig's name comes back, and none is none", () {
      Map<String, Object?> file(String? name) =>
          jsonDecode(
                jsonEncode(
                  BackupSnapshot(
                    journal: const JournalSnapshot(
                      entries: {},
                      goals: {},
                      settings: {},
                    ),
                    prefs: PrefsSnapshot(
                      localeCode: null,
                      appearance: null,
                      palette: null,
                      reminderTime: const ReminderTime(21, 30),
                      reminderWasOn: false,
                      pigName: name,
                    ),
                  ).toJson(),
                ),
              )
              as Map<String, Object?>;
      expect(BackupSnapshot.fromJson(file('Oink 🐷')).prefs.pigName, 'Oink 🐷');
      expect(BackupSnapshot.fromJson(file(null)).prefs.pigName, isNull);
    });

    // #85 with #47: with Plus, several goals are active at once, and a
    // backup carries them all.
    test('several active goals come back', () async {
      await fill(store);
      await store.putGoal(
        goal('g-second', GoalStatus.active),
        allowAnother: true,
      );
      final backup = await store.snapshot();
      expect(
        backup.goals.values.where((g) => g['status'] == GoalStatus.active.id),
        hasLength(2),
      );
      final target = await other();
      await target.replaceWith(backup);
      expect(plain(await target.snapshot()), plain(backup));
    });

    // The goal form refuses "Already saved" above the goal amount, but goals
    // saved before it did are in journals and backups: the store, the
    // snapshot and a restore keep taking them (the check is the form's only).
    test('a goal with more already saved than its amount comes back, through '
        'a sealed file', () async {
      await fill(store);
      await store.putGoal(
        goal(
          'g-over',
          GoalStatus.active,
        ).copyWith(targetMinor: 10000, startMinor: 50000),
        allowAnother: true,
      );
      final before = await store.snapshot();
      expect(
        (
          before.goals['g-over']!['target_minor'],
          before.goals['g-over']!['start_minor'],
        ),
        (10000, 50000),
      );
      final file = await sealBackup(
        BackupSnapshot(journal: before, prefs: prefs).toJson(),
        'correct horse',
        kdf: fast,
      );
      final back = BackupSnapshot.fromJson(
        await openBackup(file, 'correct horse'),
      );
      final target = await other();
      await target.replaceWith(back.journal);
      expect(plain(await target.snapshot()), plain(before));
      final over = (await target.goal('g-over'))!;
      expect((over.targetMinor, over.startMinor), (10000, 50000));
    });

    test('a failure halfway leaves the old journal exactly as it was', () async {
      await fill(store);
      final backup = await store.snapshot();
      final target = await other();
      final before = await target.snapshot();
      await expectLater(
        target.replaceWith(
          backup,
          midway: () async => throw const FileSystemException('disk full'),
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(plain(await target.snapshot()), plain(before));
    });

    test('anything the store never writes is refused before anything is '
        'touched', () async {
      await fill(store);
      final good = await store.snapshot();
      final target = await other();
      final before = await target.snapshot();

      JournalSnapshot withEntry(void Function(Map<String, Object?>) change) {
        final entries = {
          for (final MapEntry(:key, :value) in good.entries.entries)
            key: {...value},
        };
        change(entries.values.first);
        return JournalSnapshot(
          entries: entries,
          goals: good.goals,
          categories: good.categories,
          settings: good.settings,
        );
      }

      JournalSnapshot withGoal(void Function(Map<String, Object?>) change) {
        final goals = {
          for (final MapEntry(:key, :value) in good.goals.entries)
            key: {...value},
        };
        change(goals['g-active']!);
        return JournalSnapshot(
          entries: good.entries,
          goals: goals,
          categories: good.categories,
          settings: good.settings,
        );
      }

      JournalSnapshot withWant(void Function(Map<String, Object?>) change) {
        final wants = {
          for (final MapEntry(:key, :value) in good.wants.entries)
            key: {...value},
        };
        change(wants.values.firstWhere((m) => m['status'] == 'waiting'));
        return JournalSnapshot(
          entries: good.entries,
          goals: good.goals,
          categories: good.categories,
          repeats: good.repeats,
          wants: wants,
          settings: good.settings,
        );
      }

      JournalSnapshot withSetting(String key, Object? value) => JournalSnapshot(
        entries: good.entries,
        goals: good.goals,
        categories: good.categories,
        settings: {...good.settings, key: value},
      );

      JournalSnapshot withEuro(void Function(Map<String, Object?>) change) {
        final entries = {
          for (final MapEntry(:key, :value) in good.entries.entries)
            key: {...value},
        };
        change(entries.values.firstWhere((m) => m['currency'] == 'EUR'));
        return JournalSnapshot(
          entries: entries,
          goals: good.goals,
          categories: good.categories,
          repeats: good.repeats,
          settings: good.settings,
        );
      }

      JournalSnapshot withRepeat(void Function(Map<String, Object?>) change) {
        final repeats = {
          for (final MapEntry(:key, :value) in good.repeats.entries)
            key: {...value},
        };
        change(repeats.values.single);
        return JournalSnapshot(
          entries: good.entries,
          goals: good.goals,
          categories: good.categories,
          repeats: repeats,
          settings: good.settings,
        );
      }

      final bubble = good.categories['c:bubble']!;
      JournalSnapshot withCategories(
        Map<String, Map<String, Object?>> categories,
      ) => JournalSnapshot(
        entries: good.entries,
        goals: good.goals,
        categories: categories,
        settings: good.settings,
      );

      final bad = <String, JournalSnapshot>{
        // Your own categories (#49): as the store writes them, and a spend
        // in one of them has it in the backup too.
        'your own category under a built-in\'s id': withCategories({
          ...good.categories,
          'food': bubble,
        }),
        'two of your own with the same name': withCategories({
          ...good.categories,
          'c:twin': {...bubble, 'name': ' bubble TEA '},
        }),
        'your own category\'s name over the limit': withCategories({
          'c:bubble': {...bubble, 'name': 'x' * (categoryNameMax + 1)},
        }),
        'a spend in your own category the backup doesn\'t carry':
            withCategories(const {}),
        'a hidden built-in that isn\'t one': withSetting('hidden_categories', [
          'nope',
        ]),
        'an amount of 0': withEntry((m) => m['amount_minor'] = 0),
        'a float amount': withEntry((m) => m['amount_minor'] = 45.5),
        'a spend with no category': withEntry((m) => m['category'] = null),
        'a note over the limit': withEntry(
          (m) => m['note'] = 'x' * (maxNoteLength + 1),
        ),
        'no date': withEntry((m) => m.remove('local_date')),
        'an entry with no id': JournalSnapshot(
          entries: {'': good.entries.values.first},
          goals: good.goals,
          categories: good.categories,
          settings: good.settings,
        ),
        'an unreadable goal': JournalSnapshot(
          entries: good.entries,
          goals: {
            ...good.goals,
            'g-bad': {'name': 'Bike'},
          },
          categories: good.categories,
          settings: good.settings,
        ),
        // Values this build can't show: a currency it doesn't list (money
        // can't be formatted), an amount over the cap (the screens that edit
        // it can't open). A later build that adds a currency writes these.
        'an entry in a currency this build doesn\'t list': withEntry(
          (m) => m['currency'] = 'XYZ',
        ),
        // The wait list (feature 35), as the store writes it.
        'a want with no name': withWant((m) => m['name'] = ''),
        'a want waiting 3 days': withWant((m) => m['wait_days'] = 3),
        'a want in a currency this build doesn\'t list': withWant(
          (m) => m['currency'] = 'XYZ',
        ),
        'a want over the cap': withWant(
          (m) => m['amount_minor'] = maxAmountMinor + 1,
        ),
        // The gentle challenges (feature 41), as the store writes them.
        'a challenge this build lacks': withSetting('challenge', {
          'id': 'run_a_marathon',
          'started_on': '2026-11-28',
        }),
        'a challenge done on no day': withSetting('challenges_done', [
          {'id': 'wait_wants'},
        ]),
        // Category plans (feature 37), as the store writes them.
        'a plan for a category this build lacks': withSetting(
          'category_plans',
          {'pets': 1000},
        ),
        'a category plan of 0': withSetting('category_plans', {'food': 0}),
        'a category plan over the cap': withSetting('category_plans', {
          'food': maxAmountMinor + 1,
        }),
        'category plans that aren\'t a map': withSetting('category_plans', [
          'food',
        ]),
        'an entry over the cap': withEntry(
          (m) => m['amount_minor'] = maxAmountMinor + 1,
        ),
        'a goal target over the cap': withGoal(
          (m) => m['target_minor'] = maxAmountMinor + 1,
        ),
        'a goal start over the cap': withGoal(
          (m) => m['start_minor'] = maxAmountMinor + 1,
        ),
        'a plan over the cap': withSetting('plan_minor', maxAmountMinor + 1),
        'a setting that never travels': withSetting('device.account', 'x'),
        'a currency this build doesn\'t list': withSetting('currency', 'XYZ'),
        'a lowercase currency': withSetting('currency', 'thb'),
        'a plan below 1': withSetting('plan_minor', -5),
        'picks that aren\'t names': withSetting('picks', [1, 2]),
        'a celebration with no goal': withSetting('celebrated.', true),
        'a celebration that isn\'t a flag': withSetting('celebrated.g', 'yes'),
        'a pig switch that isn\'t a flag': withSetting('letters_off', 'yes'),
        'a letter month that isn\'t one': withSetting(
          'letter_dismissed',
          '2026-13',
        ),
        'a round-up switch that isn\'t a flag': withSetting('round_up_on', 1),
        // Schema 2: repeats (E) and money in another currency (#74), as the
        // store writes them.
        'an unreadable repeat': withRepeat((m) => m['kind'] = 'yearly'),
        'a repeat over the cap': withRepeat(
          (m) => m['amount_minor'] = maxAmountMinor + 1,
        ),
        'a repeat in a currency this build doesn\'t list': withRepeat(
          (m) => m['currency'] = 'XYZ',
        ),
        'a repeating spend with no category': withRepeat(
          (m) => m['category'] = null,
        ),
        // L38: a repeat's category of your own is in the file too.
        'a repeating spend in a category of your own the file doesn\'t have':
            withRepeat((m) => m['category'] = 'c:gone'),
        'a repeat with no id': JournalSnapshot(
          entries: good.entries,
          goals: good.goals,
          categories: good.categories,
          repeats: {'': good.repeats.values.single},
          settings: good.settings,
        ),
        'a rate this build can\'t read': withEuro(
          (m) => m['rate'] = {'units': 0, 'scale': 2, 'dir': 'to_home'},
        ),
        'a rate without its home amount': withEuro(
          (m) => m.remove('home_minor'),
        ),
        'a home amount over the cap': withEuro(
          (m) => m['home_minor'] = maxAmountMinor + 1,
        ),
        'a last rate this build can\'t read': withSetting('rates', {
          'EUR': {'units': -1, 'scale': 2, 'dir': 'to_home'},
        }),
        'a last rate for a currency this build doesn\'t list': withSetting(
          'rates',
          {
            'XYZ': {'units': 3912, 'scale': 2, 'dir': 'to_home'},
          },
        ),
        'a seen mark that isn\'t a time': withSetting(
          'repeats_seen_at',
          'soon',
        ),
        'seen ids that aren\'t ids': withSetting('repeats_seen_ids', [1]),
        // Feature 27: the days noted "Nothing today", as the store writes
        // them.
        'a Nothing today day that isn\'t a real day': withSetting(
          'nothing_days',
          ['2026-02-30'],
        ),
        'a Nothing today day that isn\'t a date': withSetting('nothing_days', [
          20261126,
        ]),
        'a Nothing today day noted twice': withSetting('nothing_days', [
          '2026-11-26',
          '2026-11-26',
        ]),
        'Nothing today days that aren\'t a list': withSetting(
          'nothing_days',
          '2026-11-26',
        ),
        // Feature 31: the milestones celebrated, as the store writes them.
        'a milestone this build doesn\'t know': withSetting('milestones', [
          'notes_7',
        ]),
        'a milestone celebrated twice': withSetting('milestones', [
          'first_save',
          'first_save',
        ]),
        'milestones that aren\'t a list': withSetting('milestones', 'first_save'),
      };
      for (final MapEntry(key: what, value: snapshot) in bad.entries) {
        await expectLater(
          target.replaceWith(snapshot),
          throwsA(isA<FormatException>()),
          reason: what,
        );
        expect(plain(await target.snapshot()), plain(before), reason: what);
      }
    });

    test('the reminder comes back off, at its time', () {
      final back = BackupSnapshot.fromJson(
        jsonDecode(
          jsonEncode(
            BackupSnapshot(
              journal: const JournalSnapshot(
                entries: {},
                goals: {},
                settings: {},
              ),
              prefs: prefs,
            ).toJson(),
          ),
        ),
      );
      expect(back.prefs.reminderWasOn, isTrue);
      expect(back.prefs.restoredReminder.on, isFalse);
      expect(back.prefs.restoredReminder.time.wire, '21:30');
    });
  });

  group('never in a backup', () {
    test('the lock, the device account, device-only flags and the '
        'language', () async {
      const pinHash = 'v2:c2FsdHNhbHQ=:aGFzaGhhc2g=';
      SharedPreferences.setMockInitialValues({
        'app_lock.on': true,
        'app_lock.restore_notice': true,
        'app_lock.installed': true,
        'app_lock.pin_hash': pinHash,
        'device.account': jsonEncode({'v': 1, 'id': 'device-id-7f3a'}),
        'device.account_on_device': true,
        'device.welcome_seen': true,
        // The seed's old key and Me → Language's (feature 33).
        'device.locale': 'th',
        'device.language': 'fr',
        'device.appearance': 'dark',
        'device.pig_name': 'Oink',
        'device.outfit': 'scarf',
        // The app icon (feature 44): this phone's only, never in a file.
        'device.app_icon': 'sleepy',
      });
      final local = await SharedLocalPrefs.load();
      await fill(store);
      final json = jsonEncode(
        BackupSnapshot(
          journal: await store.snapshot(),
          prefs: PrefsSnapshot.take(
            local,
            reminderOn: true,
            reminderTime: const ReminderTime(21, 30),
          ),
        ).toJson(),
      );
      for (final never in [
        'app_lock',
        pinHash,
        'device-id-7f3a',
        'device.',
        'welcome',
        'account',
      ]) {
        expect(json.contains(never), isFalse, reason: never);
      }
      // The language is this phone's: the file keeps the key, always null.
      expect(json, contains('"locale":null'));
      expect(json, isNot(contains('"th"')));
      expect(json, isNot(contains('"fr"')));
      expect(json, contains('"appearance":"dark"'));
      expect(json, contains('"pig_name":"Oink"'));
      // The pig's outfit (feature 46), as the theme travels.
      expect(json, contains('"outfit":"scarf"'));
      // The app icon doesn't: a launcher's setting, which a restore would
      // have to apply with the system's own alert.
      expect(local.appIcon, 'sleepy');
      expect(json, isNot(contains('"app_icon"')));
      expect(json, isNot(contains('appIcon')));
      expect(json, isNot(contains('"sleepy"')));
    });

    test('a restore never changes the app icon: neither the snapshot nor '
        'the restore names it', () {
      for (final path in ['lib/backup/backup_snapshot.dart', 'lib/backup/backup_flow.dart']) {
        final source = File(path).readAsStringSync();
        expect(source, contains('outfit'), reason: '$path: the prefs that travel are here');
        for (final never in ['appIcon', 'AppIcon', 'app_icon']) {
          expect(source, isNot(contains(never)), reason: '$path: $never');
        }
      }
    });

    test("the year review's put-away year: a season on this phone", () async {
      await fill(store);
      await store.hideYearReview(2026);
      final snapshot = await store.snapshot();
      expect(snapshot.settings.containsKey('year_review_hidden'), isFalse);
      expect(JournalStore.staysOnPhone, contains('year_review_hidden'));
    });

    test('every journal setting the store writes is classified: it travels '
        'or stays on the phone', () {
      final source = File('lib/journal/journal_store.dart').readAsStringSync();
      final written = {
        for (final m in RegExp(
          r"_settings\s*\.record\(\s*'([^']+)'",
        ).allMatches(source))
          m[1]!,
      };
      expect(written, isNotEmpty);
      for (final key in written) {
        expect(
          key.startsWith('celebrated.') ||
              JournalStore.travels.contains(key) ||
              JournalStore.staysOnPhone.contains(key),
          isTrue,
          reason: '$key: add it to JournalStore.travels or staysOnPhone',
        );
      }
      expect(
        JournalStore.travels.difference(written),
        isEmpty,
        reason: 'a key that travels but nothing writes',
      );
      // A new store (a later feature's records) is a choice as well: it
      // goes in the backup, with a schema step, or it's named as staying.
      final stores = {
        for (final m in RegExp(
          r"(?:store|StoreRef<[^>]*>)\(\s*'([^']+)'",
        ).allMatches(source))
          m[1]!,
      };
      expect(stores, JournalStore.backedUpStores);
    });
  });

  group('schema 3', () {
    test('the journal settings that travel, pinned', () {
      // A setting that starts to travel raises the schema (with its step),
      // and is added here. Schema 4 (receipt photos, feature 43) and schema 5
      // (the wait list's store, feature 35) added no setting; schema 6 the
      // gentle challenges (feature 41); schema 7 the category plans (feature
      // 37); schema 8 the pig's outfit (feature 46), in prefs; schema 9 a
      // repeat in your own category (L38), no setting.
      expect(backupSchema, 9);
      expect(JournalStore.travels, {
        'currency',
        'picks',
        'plan_minor',
        'onboarded',
        'reminder_offer',
        'hidden_categories',
        'yesterday_feel_off',
        'letters_off',
        'letter_dismissed',
        'repeats_seen_at',
        'repeats_seen_ids',
        'rates',
        // Schema 3: features 28, 27 and 31.
        'round_up_on',
        'nothing_days',
        'milestones',
        // Schema 6: feature 41.
        'challenge',
        'challenges_done',
        // Schema 7: feature 37.
        'category_plans',
      });
      expect(JournalStore.travels, hasLength(18));
    });

    test('a schema 2 file, from before round-up saves, still restores: '
        'with round-up off', () async {
      await fill(store);
      final full = await store.snapshot();
      final two =
          jsonDecode(
                jsonEncode(BackupSnapshot(journal: full, prefs: prefs).toJson()),
              )
              as Map<String, Object?>;
      two['schema'] = 2;
      ((two['journal']! as Map<String, Object?>)['settings']!
              as Map<String, Object?>)
          ..remove('round_up_on')
          ..remove('nothing_days')
          ..remove('milestones');
      final back = BackupSnapshot.fromJson(two);
      final target = await other();
      await target.replaceWith(back.journal);
      expect(await target.roundUpOn(), isFalse);
      expect((await target.entries()).length, full.entries.length);
    });

    test('a schema 6 file, from before category plans, still restores: '
        'with none (feature 37)', () async {
      await fill(store);
      final full = await store.snapshot();
      expect(full.settings['category_plans'], {
        'food': 300000,
        'c:bubble': 50000,
      });
      final six =
          jsonDecode(
                jsonEncode(BackupSnapshot(journal: full, prefs: prefs).toJson()),
              )
              as Map<String, Object?>;
      six['schema'] = 6;
      ((six['journal']! as Map<String, Object?>)['settings']!
              as Map<String, Object?>)
          .remove('category_plans');
      final back = BackupSnapshot.fromJson(six);
      final target = await other();
      await target.replaceWith(back.journal);
      expect(await target.categoryPlans(), isEmpty);
      expect(await target.activeChallenge(), isNotNull);
      expect((await target.entries()).length, full.entries.length);
    });

    test('a schema 5 file, from before the gentle challenges, still '
        'restores: with none on and none done (feature 41)', () async {
      await fill(store);
      final full = await store.snapshot();
      final five =
          jsonDecode(
                jsonEncode(BackupSnapshot(journal: full, prefs: prefs).toJson()),
              )
              as Map<String, Object?>;
      five['schema'] = 5;
      ((five['journal']! as Map<String, Object?>)['settings']!
              as Map<String, Object?>)
          ..remove('challenge')
          ..remove('challenges_done');
      final back = BackupSnapshot.fromJson(five);
      final target = await other();
      await target.replaceWith(back.journal);
      expect(await target.activeChallenge(), isNull);
      expect(await target.challengesDone(), isEmpty);
      expect((await target.wants()).length, full.wants.length);
    });

    test('a schema 4 file, from before the wait list, still restores: with '
        'no wants (feature 35)', () async {
      await fill(store);
      final full = await store.snapshot();
      final four =
          jsonDecode(
                jsonEncode(BackupSnapshot(journal: full, prefs: prefs).toJson()),
              )
              as Map<String, Object?>;
      four['schema'] = 4;
      (four['journal']! as Map<String, Object?>).remove('wants');
      final back = BackupSnapshot.fromJson(four);
      expect(back.journal.wants, isEmpty);
      final target = await other();
      await target.replaceWith(back.journal);
      expect(await target.wants(), isEmpty, reason: "the old journal's went");
      expect((await target.entries()).length, full.entries.length);
    });
  });

  group('schema 9: a repeat in a category of your own (L38)', () {
    /// [fill]'s journal (filled here unless [filled]), its rent repeating
    /// in Bubble tea instead.
    Future<JournalSnapshot> ownRepeat({bool filled = false}) async {
      if (!filled) await fill(store);
      final rent = (await store.repeats()).single;
      await store.updateRepeat(rent.copyWith(customCategory: 'c:bubble'));
      return store.snapshot();
    }

    test('only a file that holds one is schema 9; any other is schema 8, '
        'as before', () async {
      await fill(store);
      final plainFile = BackupSnapshot(journal: await store.snapshot(), prefs: prefs);
      expect(plainFile.toJson()['schema'], 8);
      expect(jsonEncode(plainFile.toJson()), startsWith('{"schema":8,"journal":{'));
      final own = BackupSnapshot(journal: await ownRepeat(filled: true), prefs: prefs);
      expect(own.toJson()['schema'], 9);
      expect(
        (own.toJson()['journal']! as Map<String, Object?>)['repeats'],
        own.journal.repeats,
      );
    });

    for (final (way, roundTrip) in ways) {
      test('it comes back whole, through a sealed file$way', () async {
        final before = await ownRepeat();
        final repeat = before.repeats.values.single;
        expect(repeat['category'], 'c:bubble');
        final back = BackupSnapshot.fromJson(
          await roundTrip(BackupSnapshot(journal: before, prefs: prefs).toJson()),
        );
        final target = await other();
        await target.replaceWith(back.journal);
        expect(plain(await target.snapshot()), plain(before));
        final r = (await target.repeats()).single;
        expect((r.category, r.customCategory), (null, 'c:bubble'));
      });
    }

    test('a build that reads only schema 8 says it needs updating, and '
        'restores none of it', () async {
      final json = jsonDecode(
        jsonEncode(BackupSnapshot(journal: await ownRepeat(), prefs: prefs).toJson()),
      );
      expect(
        () => BackupSnapshot.fromJson(json, schema: 8),
        throwsA(isA<BackupTooNew>()),
      );
    });

    test('a schema 8 file reads through its step to 9, as it is', () async {
      await fill(store);
      final eight = jsonDecode(
        jsonEncode(BackupSnapshot(journal: await store.snapshot(), prefs: prefs).toJson()),
      ) as Map<String, Object?>;
      expect(eight['schema'], 8);
      final stepped = backupMigrations[8]!(eight);
      expect(stepped['schema'], 9);
      expect({...stepped}..remove('schema'), {...eight}..remove('schema'));
      expect(
        () => backupMigrations[8]!({'schema': 8}),
        throwsA(isA<NotABackup>()),
      );
    });
  });

  group('a snapshot this build can\'t read', () {
    Map<String, Object?> json() => BackupSnapshot(
      journal: const JournalSnapshot(entries: {}, goals: {}, settings: {}),
      prefs: prefs,
    ).toJson();

    test('not a backup', () {
      Map<String, Object?> edited(void Function(Map<String, Object?>) f) {
        final m = jsonDecode(jsonEncode(json())) as Map<String, Object?>;
        f(m);
        return m;
      }

      Map<String, Object?> part(Map<String, Object?> m, String key) =>
          m[key]! as Map<String, Object?>;

      final bad = <String, Object?>{
        'null': null,
        'a list': [],
        'no schema': edited((m) => m.remove('schema')),
        'a schema as text': edited((m) => m['schema'] = '1'),
        'schema 0': edited((m) => m['schema'] = 0),
        'no journal': edited((m) => m.remove('journal')),
        'entries as a list': edited((m) => part(m, 'journal')['entries'] = []),
        'an entry that isn\'t a map': edited(
          (m) => part(m, 'journal')['entries'] = {'e1': 'x'},
        ),
        'an entry with no id': edited(
          (m) => part(m, 'journal')['entries'] = {'': <String, Object?>{}},
        ),
        'no repeats': edited((m) => part(m, 'journal').remove('repeats')),
        'repeats as a list': edited((m) => part(m, 'journal')['repeats'] = []),
        'no wants': edited((m) => part(m, 'journal').remove('wants')),
        'wants as a list': edited((m) => part(m, 'journal')['wants'] = []),
        'no prefs': edited((m) => m.remove('prefs')),
        'a pig name as a number': edited(
          (m) => part(m, 'prefs')['pig_name'] = 3,
        ),
        'a time past midnight': edited(
          (m) => part(m, 'prefs')['reminder_time'] = '25:00',
        ),
        'a time without minutes': edited(
          (m) => part(m, 'prefs')['reminder_time'] = '9',
        ),
        'reminder on as text': edited(
          (m) => part(m, 'prefs')['reminder_on'] = 'yes',
        ),
        'a language as a number': edited((m) => part(m, 'prefs')['locale'] = 3),
      };
      for (final MapEntry(key: what, value: value) in bad.entries) {
        expect(
          () => BackupSnapshot.fromJson(value),
          throwsA(isA<NotABackup>()),
          reason: what,
        );
      }
    });

    test('a newer schema: the app needs updating first', () {
      expect(
        () => BackupSnapshot.fromJson({...json(), 'schema': backupSchema + 1}),
        throwsA(isA<BackupTooNew>()),
      );
    });

    test('an older schema is migrated first, and a missing step refuses', () {
      const next = backupSchema + 1;
      final newest = {...json(), 'schema': backupSchema};
      final migrated = BackupSnapshot.fromJson(
        newest,
        schema: next,
        migrations: {
          backupSchema: (m) => {
            ...m,
            'schema': next,
            'prefs': {...m['prefs']! as Map<String, Object?>, 'palette': 'p'},
          },
        },
      );
      expect(migrated.prefs.palette, 'p');
      expect(
        () => BackupSnapshot.fromJson(newest, schema: next, migrations: const {}),
        throwsA(isA<NotABackup>()),
      );
    });

    test('a schema 2 file, from before Nothing today and milestones, still '
        'restores: without them, and its milestones then pass quietly', () async {
      await fill(store);
      final full = await store.snapshot();
      final two =
          jsonDecode(
                jsonEncode(BackupSnapshot(journal: full, prefs: prefs).toJson()),
              )
              as Map<String, Object?>;
      two['schema'] = 2;
      final settings =
          (two['journal']! as Map<String, Object?>)['settings']!
              as Map<String, Object?>;
      settings
        ..remove('round_up_on')
        ..remove('nothing_days')
        ..remove('milestones');
      final back = BackupSnapshot.fromJson(two);
      final target = await other();
      await target.replaceWith(back.journal);
      expect(await target.nothingDays(), isEmpty);
      expect(await target.milestones(), isNull, reason: 'never checked here');
      expect(
        await target.celebrateMilestones(
          show: true,
          today: DateTime(2026, 11, 28),
          zone: 'Asia/Bangkok',
        ),
        isNull,
        reason: 'the first check is quiet',
      );
      expect((await target.entries()).length, full.entries.length);
    });

    test('a schema 7 file, from before outfits, still reads: no outfit '
        '(feature 46); a schema 8 one brings it back', () {
      final eight = jsonDecode(jsonEncode(json())) as Map<String, Object?>;
      (eight['prefs']! as Map<String, Object?>)['outfit'] = 'beanie';
      expect(BackupSnapshot.fromJson(eight).prefs.outfit, 'beanie');
      final seven = jsonDecode(jsonEncode(json())) as Map<String, Object?>;
      seven['schema'] = 7;
      (seven['prefs']! as Map<String, Object?>).remove('outfit');
      final back = BackupSnapshot.fromJson(seven);
      expect(back.prefs.outfit, isNull);
      expect(back.prefs.localeCode, 'th');
    });

    test('a schema 1 file, from before repeats, still reads: no repeats and '
        'no pig name', () {
      final one = jsonDecode(jsonEncode(json())) as Map<String, Object?>;
      one['schema'] = 1;
      (one['journal']! as Map<String, Object?>).remove('repeats');
      (one['prefs']! as Map<String, Object?>).remove('pig_name');
      final back = BackupSnapshot.fromJson(one);
      expect(back.journal.repeats, isEmpty);
      expect(back.prefs.pigName, isNull);
      expect(back.prefs.localeCode, 'th');
      expect(back.prefs.reminderTime.wire, '21:30');
    });
  });
}
