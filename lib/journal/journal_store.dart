import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:io' show Directory, File;

import 'package:flutter/foundation.dart' show Uint8List, defaultTargetPlatform, visibleForTesting;
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sembast/sembast_io.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:uuid/uuid.dart';

import '../backup/backup_snapshot.dart'
    show BackupJpeg, JournalSnapshot, backupPhotosMaxBytes;
import '../challenges/challenges.dart';
import '../core/backup.dart';
import '../core/clock.dart';
import '../goal/goal_progress.dart';
import '../money/currency.dart' show supportedCurrencies;
import '../money/money.dart' show maxAmountMinor;
import '../money/rate.dart';
import '../pig/milestones.dart';
import '../pig/pig_mood.dart' show HappyPick;
import '../repeat/repeat.dart';
import '../repeat/schedule.dart';
import '../wants/want.dart';
import 'category.dart';
import 'entry.dart';
import 'entry_draft.dart';
import 'goal.dart';
import 'receipt_compress.dart';
import 'receipt_photos.dart';

/// The longest note, in characters as a person counts them (graphemes).
const maxNoteLength = 80;

/// The journal on the phone: entries, goals, repeats and the journal's own
/// settings, in one sembast file. Nothing here ever leaves the phone.
/// Listeners hear about every write.
class JournalStore extends ChangeNotifier {
  JournalStore._(this._db, {required this._clock, String Function()? newId, this._photos, this._drafts})
    : _newId = newId ?? (() => const Uuid().v4());

  /// The journal's file, in the app's private support folder (on Android,
  /// files/): the phone's backup rules name it (decision 72).
  static const fileName = 'journal.db';

  /// The journal's format. 2 since entries in another currency (feature 19):
  /// a journal of a later format, written by a newer Piggybow, is refused
  /// ([JournalTooNew]), never half-read.
  static const format = 2;

  /// The journal file in the app's private support folder.
  static Future<JournalStore> open({required Clock clock}) async =>
      openIn(await getApplicationSupportDirectory(), clock: clock);

  /// Whether the app's private support folder has no journal file yet. Read
  /// before [open], which makes one (main.dart: an iPhone start without it
  /// forgets the prefs a backup brought back).
  static Future<bool> missingHere() async =>
      missingIn(await getApplicationSupportDirectory());

  /// Whether [dir] has no journal file yet.
  static Future<bool> missingIn(Directory dir) async =>
      !await File('${dir.path}/$fileName').exists();

  /// The journal file in [dir] ([open]'s folder, or a test's). On an iPhone,
  /// [dir] is first kept out of every backup, at every start and before the
  /// file opens: the journal is never in a cloud backup someone else could
  /// read. [dir] holds only the journal, its receipt photos' folder
  /// (ReceiptPhotos.inside), which marks itself too, and the entry sheet's
  /// draft (DraftFile.inside). On Android the backup rules decide
  /// (res/xml-v28): they name only the journal.
  @visibleForTesting
  static Future<JournalStore> openIn(Directory dir, {required Clock clock}) async {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await excludeFromBackup(dir.path);
    }
    final db = await databaseFactoryIo.openDatabase('${dir.path}/$fileName');
    await _checkFormat(db);
    final store = JournalStore._(
      db,
      clock: clock,
      photos: ReceiptPhotos.inside(dir),
      drafts: DraftFile.inside(dir),
    );
    await store._startPhotos();
    return store;
  }

  /// An empty journal in memory (tests); [factory] opens the same one again.
  /// Its receipt photos are kept in [photos], and the sheet's draft in
  /// [drafts], when given.
  static Future<JournalStore> inMemory({
    required Clock clock,
    String Function()? newId,
    DatabaseFactory? factory,
    ReceiptPhotos? photos,
    DraftFile? drafts,
  }) async {
    final db = await (factory ?? newDatabaseFactoryMemory()).openDatabase('journal.db');
    await _checkFormat(db);
    final store = JournalStore._(db, clock: clock, newId: newId, photos: photos, drafts: drafts);
    await store._startPhotos();
    return store;
  }

  /// Refuses a newer format; marks an older (or a new) journal with this one.
  static Future<void> _checkFormat(Database db) async {
    final stored = await _settings.record('format').get(db);
    if (stored is int && stored > format) {
      await db.close();
      throw JournalTooNew(stored);
    }
    if (stored != format) await _settings.record('format').put(db, format);
  }

  final Database _db;
  final Clock _clock;
  final String Function() _newId;

  /// The entries' receipt photos (feature 43): a photo goes when it's
  /// replaced or removed, when its deleted entry can't be put back any more
  /// ([forgetDeleted]), with [wipe], on a restore ([replaceWith]), and at
  /// every start when nothing names it.
  final ReceiptPhotos? _photos;

  /// Every photo an entry names, or a deleted one Undo can still put back,
  /// read from the records as stored (even one this build can't read keeps
  /// its photo).
  Future<Set<String>> _namedPhotos() async => {
    for (final record in [for (final s in await _entries.find(_db)) s.value, ..._deleted.values])
      if (record['photo'] case final String id when ReceiptPhotos.isId(id)) id,
  };

  /// At every start: the folder marked out of the phone's own backup again,
  /// and every photo nothing names swept (one whose entry was deleted just
  /// before the app closed, or saved for an entry that was never written),
  /// but a fresh draft's: they wait for the sheet it comes back to
  /// (restoreDraft). A failure here never stops the journal opening: the
  /// next start tries again, and a photo is never written without the mark.
  Future<void> _startPhotos() async {
    final photos = _photos;
    if (photos == null) return;
    try {
      await photos.prepare();
      final draft = await pendingDraft();
      await photos.keepOnly({...await _namedPhotos(), ...?draft?.photos});
    } on Object {
      // Tried again at the next start.
    }
  }

  // ------------------------------------------------------------ the draft

  /// The entry sheet's draft (EntryDraft): kept while a photo pick is out,
  /// beside the journal, never in it.
  final DraftFile? _drafts;

  /// How long a draft is kept for the person to come back to.
  static const draftMaxAge = Duration(days: 1);

  /// Keeps [draft], with when it was kept.
  Future<void> saveDraft(EntryDraft draft) async {
    await _drafts?.write(jsonEncode({'saved_at': _clock.nowUtc().toIso8601String(), ...draft.toJson()}));
  }

  /// The draft kept, when there's one at most a day old ([draftMaxAge]).
  /// An older or unreadable one is deleted.
  Future<EntryDraft?> pendingDraft() async {
    final drafts = _drafts;
    if (drafts == null) return null;
    try {
      final text = await drafts.read();
      if (text == null) return null;
      final json = jsonDecode(text);
      final saved = json is Map ? DateTime.tryParse('${json['saved_at']}') : null;
      final draft = EntryDraft.fromJson(json);
      if (draft != null && saved != null && _clock.nowUtc().difference(saved).abs() <= draftMaxAge) {
        return draft;
      }
    } on Object {
      // Unreadable: deleted below.
    }
    await dropDraft();
    return null;
  }

  /// Deletes the draft; none is fine.
  Future<void> dropDraft() async {
    try {
      await _drafts?.delete();
    } on Object {
      // The next start's read drops it.
    }
  }

  /// Keeps [jpeg], the app's copy (compressReceipt), as a new photo that
  /// no entry names yet: an Add or an edit names it on Save, and until then
  /// [discardPhoto] deletes it (or the next start's sweep does). A copy with
  /// any metadata is refused here too, never kept.
  Future<String> savePhoto(Uint8List jpeg) async {
    final photos = _photos;
    if (photos == null) throw StateError("no photo folder");
    if (jpegMetadataSegments(jpeg).isNotEmpty) throw const ReceiptPhotoRefused("metadata");
    // Always a v4 uuid, whatever makes the journal's other ids.
    final id = const Uuid().v4();
    await photos.save(id, jpeg);
    return id;
  }

  /// Photo [id]'s bytes, or null.
  Future<Uint8List?> readPhoto(String id) async =>
      ReceiptPhotos.isId(id) ? await _photos?.read(id) : null;

  /// Photo [id] as a backup carries it, or null when it isn't there.
  Future<BackupJpeg?> photoForBackup(String id) async =>
      ReceiptPhotos.isId(id) ? await _photos?.forBackup(id) : null;

  /// Deletes photo [id], unless an entry names it or a deleted entry Undo
  /// can still put back names it: a photo picked in the sheet and then
  /// replaced, removed or never saved.
  Future<void> discardPhoto(String id) async {
    if (!ReceiptPhotos.isId(id) || (await _namedPhotos()).contains(id)) return;
    await _dropPhoto(id);
  }

  /// Deletes photo [id]; a failure leaves it for the next start's sweep.
  Future<void> _dropPhoto(String? id) async {
    if (id == null) return;
    try {
      await _photos?.delete(id);
    } on Object {
      // The next start's sweep takes it.
    }
  }

  /// The entries [deleteEntry] took out, by id, each record as it was: what
  /// [restoreEntry] can put back (Undo). Only in memory, as Undo lasts only
  /// as long as its message; a restore from a file and Delete everything
  /// clear it, so Undo never brings an entry into another journal.
  final _deleted = <String, Map<String, Object?>>{};

  static final _entries = stringMapStoreFactory.store('entries');
  static final _goals = stringMapStoreFactory.store('goals');
  static final _categories = stringMapStoreFactory.store('categories');
  static final _repeats = stringMapStoreFactory.store('repeats');
  static final _wants = stringMapStoreFactory.store('wants');
  static final _settings = StoreRef<String, Object?>('settings');

  // ------------------------------------------------------------ settings

  /// The journal's currency (ISO 4217), or null before it's chosen.
  Future<String?> currency() async =>
      await _settings.record('currency').get(_db) as String?;

  Future<void> setCurrency(String code) async {
    await _settings.record('currency').put(_db, code);
    notifyListeners();
  }

  /// What makes the pig happy (onboarding O2, Me). Until it's been picked:
  /// saving something each week.
  Future<Set<HappyPick>> picks() async {
    final ids = await _settings.record('picks').get(_db);
    final picks = {
      for (final id in ids is List ? ids : const [])
        ...HappyPick.values.where((p) => p.name == id),
    };
    return picks.isEmpty ? {HappyPick.save} : picks;
  }

  Future<void> setPicks(Set<HappyPick> picks) async {
    await _settings.record('picks').put(_db, [for (final p in picks) p.name]);
    notifyListeners();
  }

  /// The weekly spending plan, in minor units; null when there's none.
  Future<int?> planMinor() async {
    final v = await _settings.record('plan_minor').get(_db);
    return v is int && v > 0 ? v : null;
  }

  Future<void> setPlanMinor(int? minor) async {
    final record = _settings.record('plan_minor');
    if (minor == null) {
      await record.delete(_db);
    } else {
      await record.put(_db, minor);
    }
    notifyListeners();
  }

  /// The monthly plan per spending category (feature 37), by category id,
  /// in minor units of the home currency; empty when none is set.
  Future<Map<String, int>> categoryPlans() async {
    final v = await _settings.record('category_plans').get(_db);
    if (v is! Map) return const {};
    return {
      for (final MapEntry(:key, :value) in v.entries)
        if (key is String && value is int && value > 0) key: value,
    };
  }

  /// Sets [categoryId]'s monthly plan to [minor] (feature 37): a built-in's
  /// id or one of your own, above 0 and at most the cap.
  Future<void> setCategoryPlan(String categoryId, int minor) async {
    if (!_planCategory(categoryId)) {
      throw ArgumentError.value(categoryId, 'categoryId', 'not a category');
    }
    if (minor <= 0 || minor > maxAmountMinor) {
      throw ArgumentError.value(minor, 'minor', 'not a plan amount');
    }
    await _db.transaction((txn) async {
      final record = _settings.record('category_plans');
      final now = await record.get(txn);
      await record.put(txn, {
        if (now is Map) ...now.cast<String, Object?>(),
        categoryId: minor,
      });
    });
    notifyListeners();
  }

  /// Takes [categoryId]'s plan away (feature 37), silently; nothing happens
  /// when it has none.
  Future<void> removeCategoryPlan(String categoryId) async {
    await _db.transaction((txn) async {
      final record = _settings.record('category_plans');
      final now = await record.get(txn);
      if (now is! Map || !now.containsKey(categoryId)) return;
      final rest = {...now.cast<String, Object?>()}..remove(categoryId);
      if (rest.isEmpty) {
        await record.delete(txn);
      } else {
        await record.put(txn, rest);
      }
    });
    notifyListeners();
  }

  /// A category a plan can be for: a built-in's id, or one of your own.
  static bool _planCategory(Object? id) =>
      SpendCategory.fromId(id) != null ||
      (CustomCategory.isCustomId(id) &&
          (id as String).length > CustomCategory.idPrefix.length);

  /// Whether nothing was noted or set yet: no entry, no goal, no repeat, no
  /// picks and no plan (the currency may be set). Launch fixtures write only
  /// into such a journal.
  Future<bool> isBlank() async =>
      await _entries.count(_db) == 0 &&
      await _goals.count(_db) == 0 &&
      await _repeats.count(_db) == 0 &&
      await _wants.count(_db) == 0 &&
      !await _settings.record('picks').exists(_db) &&
      !await _settings.record('plan_minor').exists(_db) &&
      !await _settings.record('category_plans').exists(_db);

  /// Whether onboarding (plan §3.1) was finished; Delete everything erases
  /// it with the rest.
  Future<bool> onboarded() async =>
      await _settings.record('onboarded').get(_db) == true;

  Future<void> setOnboarded() async {
    await _settings.record('onboarded').put(_db, true);
    notifyListeners();
  }

  /// Whether the reminder offer on Home was answered (it shows once).
  Future<bool> reminderOfferAnswered() async =>
      await _settings.record('reminder_offer').get(_db) == true;

  Future<void> answerReminderOffer() async {
    await _settings.record('reminder_offer').put(_db, true);
    notifyListeners();
  }

  /// How many "Not today"s answer the offer for good, as "No thanks" does.
  static const reminderOfferLaterMax = 3;

  /// The day (YYYY-MM-DD) "Not today" put the reminder offer away: it stays
  /// away for the rest of that day.
  Future<String?> reminderOfferLaterOn() async =>
      await _settings.record('reminder_offer_later_day').get(_db) as String?;

  /// How many times "Not today" was used on the reminder offer.
  Future<int> reminderOfferLaterCount() async =>
      await _settings.record('reminder_offer_later_count').get(_db) as int? ??
      0;

  /// "Not today" on Home's reminder offer: away for [today]; the
  /// [reminderOfferLaterMax]th time it's answered for good, with the
  /// reminder left off.
  Future<void> putReminderOfferAway(String today) async {
    await _db.transaction((txn) async {
      final count = (await _settings
                  .record('reminder_offer_later_count')
                  .get(txn) as int? ??
              0) +
          1;
      await _settings.record('reminder_offer_later_day').put(txn, today);
      await _settings.record('reminder_offer_later_count').put(txn, count);
      if (count >= reminderOfferLaterMax) {
        await _settings.record('reminder_offer').put(txn, true);
      }
    });
    notifyListeners();
  }

  /// Whether Home asks how yesterday's spends felt (Me → Your pig): on until
  /// it's switched off. Delete everything clears it with the journal.
  Future<bool> yesterdayFeelOn() async =>
      await _settings.record('yesterday_feel_off').get(_db) != true;

  Future<void> setYesterdayFeelOn(bool on) async {
    await _settings.record('yesterday_feel_off').put(_db, !on);
    notifyListeners();
  }

  /// The day (YYYY-MM-DD) "Not now" hid that question: it stays hidden for
  /// the rest of that day.
  Future<String?> yesterdayFeelHiddenOn() async =>
      await _settings.record('yesterday_feel_hidden').get(_db) as String?;

  Future<void> hideYesterdayFeel(String today) async {
    await _settings.record('yesterday_feel_hidden').put(_db, today);
    notifyListeners();
  }

  /// Whether Home shows the pig's monthly letter (Me → Your pig): on until
  /// it's switched off. Delete everything clears it with the journal.
  Future<bool> lettersOn() async =>
      await _settings.record('letters_off').get(_db) != true;

  Future<void> setLettersOn(bool on) async {
    await _settings.record('letters_off').put(_db, !on);
    notifyListeners();
  }

  /// The month (YYYY-MM) whose letter "Thanks!" put away.
  Future<String?> letterDismissed() async =>
      await _settings.record('letter_dismissed').get(_db) as String?;

  Future<void> dismissLetter(String month) async {
    await _settings.record('letter_dismissed').put(_db, month);
    notifyListeners();
  }

  /// The year whose review (feature 45) "Not now" put away from Home; its
  /// row in Me still opens it. Null: none.
  Future<int?> yearReviewHidden() async {
    final v = await _settings.record('year_review_hidden').get(_db);
    return v is int ? v : null;
  }

  Future<void> hideYearReview(int year) async {
    await _settings.record('year_review_hidden').put(_db, year);
    notifyListeners();
  }

  /// Whether a spend offers to round it up and save the difference toward
  /// the goal (Me → Money → Round-up saves, feature 28): off until it's
  /// switched on. Delete everything clears it with the journal.
  Future<bool> roundUpOn() async =>
      await _settings.record('round_up_on').get(_db) == true;

  Future<void> setRoundUpOn(bool on) async {
    await _settings.record('round_up_on').put(_db, on);
    notifyListeners();
  }

  /// When Home's "Added from your repeats" was last put away with OK (UTC),
  /// or null: the card shows what repeats added after it.
  Future<DateTime?> repeatsSeenAt() async {
    final v = await _settings.record('repeats_seen_at').get(_db);
    return v is String ? DateTime.tryParse(v)?.toUtc() : null;
  }

  /// Entries the card showed that were "added" after that OK (under a clock
  /// set ahead): seen all the same.
  Future<Set<String>> repeatsSeenIds() async {
    final v = await _settings.record('repeats_seen_ids').get(_db);
    return v is List
        ? {for (final id in v) ?(id is String ? id : null)}
        : <String>{};
  }

  /// OK on Home's "Added from your repeats": everything it showed is seen.
  /// The mark is now; entries "added" after now (under a clock that was set
  /// ahead) are kept by id, those from earlier OKs too, so they stay put
  /// away while the ones added later, in real time, still show. An id goes
  /// once its entry is gone or the mark has passed it.
  Future<void> markRepeatsSeen(Iterable<Entry> shown) async {
    final now = _clock.nowUtc();
    await _db.transaction((txn) async {
      final kept = await _settings.record('repeats_seen_ids').get(txn);
      final ids = <String>{
        if (kept is List)
          for (final id in kept) ?(id is String ? id : null),
        for (final e in shown)
          if (e.createdAt.isAfter(now)) e.id,
      };
      final still = <String>[];
      for (final id in ids) {
        final m = await _entries.record(id).get(txn);
        final e = m == null ? null : Entry.fromMap(id, m);
        if (e != null && e.createdAt.isAfter(now)) still.add(id);
      }
      await _settings
          .record('repeats_seen_at')
          .put(txn, now.toIso8601String());
      await _settings.record('repeats_seen_ids').put(txn, still);
    });
    notifyListeners();
  }

  // ------------------------------------------------------- nothing today

  /// The days (YYYY-MM-DD) noted with "Nothing today" (feature 27): noted,
  /// with no money. A spend on one of them takes its mark away; the spend
  /// keeps the day noted.
  Future<Set<String>> nothingDays() => _nothingDaysIn(_db);

  Future<Set<String>> _nothingDaysIn(DatabaseClient client) async {
    final v = await _settings.record('nothing_days').get(client);
    return {
      if (v is List)
        for (final day in v) ?(day is String ? day : null),
    };
  }

  /// "Nothing today": [day] (YYYY-MM-DD) noted, with no money.
  Future<void> markNothingDay(String day) async {
    if (parseWireDate(day) == null) throw ArgumentError.value(day, 'day');
    await _db.transaction((txn) async {
      final days = await _nothingDaysIn(txn);
      if (days.add(day)) await _putNothingDays(txn, days);
    });
    notifyListeners();
  }

  /// Its Undo: [day] is no longer noted that way.
  Future<void> unmarkNothingDay(String day) async {
    await _db.transaction((txn) async {
      final days = await _nothingDaysIn(txn);
      if (days.remove(day)) await _putNothingDays(txn, days);
    });
    notifyListeners();
  }

  /// A spend on a day noted "Nothing today" takes its mark away: the day had
  /// a spend after all, and stays noted by it.
  Future<void> _spendClearsNothingDay(DatabaseClient client, Entry e) async {
    if (e.type != EntryType.spent) return;
    final days = await _nothingDaysIn(client);
    if (days.remove(e.localDate)) await _putNothingDays(client, days);
  }

  Future<void> _putNothingDays(DatabaseClient client, Set<String> days) =>
      _settings.record('nothing_days').put(client, [...days]..sort());

  // ---------------------------------------------------------- milestones

  /// The gentle milestones celebrated (feature 31), each once; null while
  /// none was ever checked (a journal from before them, or a new one).
  Future<Set<Milestone>?> milestones() async =>
      _milestonesIn(await _settings.record('milestones').get(_db));

  static Set<Milestone>? _milestonesIn(Object? v) =>
      v is List ? {for (final id in v) ?Milestone.fromId(id)} : null;

  /// Feature 31, in one transaction: the milestone Home's pig shows now, if
  /// any, celebrated as it's returned. Only with [show] (Home on screen):
  /// otherwise a milestone reached waits, however it was reached. A journal
  /// never checked before (a new one, one from before milestones, or one
  /// restored from such a backup) celebrates what it has already reached
  /// quietly, shown or not, and shows nothing. The person's own entries
  /// count, never a repeat's; [today] and [zone] are the phone's (LocalDay),
  /// the month counting from the day the first entry was added there.
  Future<Milestone?> celebrateMilestones({
    required bool show,
    required DateTime today,
    required String zone,
  }) async {
    var changed = false;
    final shown = await _db.transaction<Milestone?>((txn) async {
      var celebrated = _milestonesIn(
        await _settings.record('milestones').get(txn),
      );
      final ownEntries = [
        for (final s in await _entries.find(txn))
          if (Entry.fromMap(s.key, s.value) case final e? when !e.auto) e,
      ];
      final own = [
        for (final e in ownEntries)
          MilestoneEntry(
            id: e.id,
            saved: e.type == EntryType.saved,
            addedOn: Clock.localDateOf(e.createdAt, zone),
          ),
      ];
      final reached = milestonesReached(own, today);
      // A goal reached outranks every milestone the same Add reached: its
      // own line shows ("You reached …"), and the milestones that Add
      // reached are kept as shown, so none comes later out of place. Only
      // those: one that comes due later (a month passing) still shows.
      if (celebrated != null) {
        final kept = await _milestonesOfAGoalReachingAdd(
          txn,
          ownEntries,
          zone,
        );
        if (!celebrated.containsAll(kept)) {
          final now = {...celebrated, ...kept};
          await _settings.record('milestones').put(txn, [
            for (final m in Milestone.values)
              if (now.contains(m)) m.id,
          ]);
          celebrated = now;
          changed = true;
        }
      }
      if (celebrated != null && !show) return null;
      final due = celebrated == null ? null : dueMilestone(reached, celebrated);
      if (celebrated != null && due == null) return null;
      final now = celebrated == null ? reached : {...celebrated, due!};
      await _settings.record('milestones').put(txn, [
        for (final m in Milestone.values)
          if (now.contains(m)) m.id,
      ]);
      changed = true;
      // A first save into a goal that already had money in it begins no
      // rainbow: it counts as shown, and the pig's usual line for a save
      // stays.
      if (due == Milestone.firstSave &&
          await _firstSaveWentToAStartedGoal(txn, ownEntries)) {
        return null;
      }
      return due;
    });
    if (changed) notifyListeners();
    return shown;
  }

  /// Whether the first of [own] saves (by when it was added) went to a goal
  /// that was made with money already saved in it.
  Future<bool> _firstSaveWentToAStartedGoal(
    DatabaseClient client,
    List<Entry> own,
  ) async {
    Entry? first;
    for (final e in own) {
      if (e.type != EntryType.saved) continue;
      if (first == null || e.createdAt.isBefore(first.createdAt)) first = e;
    }
    final goalId = first?.goalId;
    if (goalId == null) return false;
    final m = await _goals.record(goalId).get(client);
    final goal = m == null ? null : Goal.fromMap(goalId, m);
    return goal != null && goal.startMinor > 0;
  }

  /// The milestones the newest of [own] entries (by when it was added)
  /// reached itself, when that Add also reached a goal (a goal stamped
  /// reached at or after it): those reached on its day with it, less those
  /// reached without it. Empty when the newest Add reached no goal.
  Future<Set<Milestone>> _milestonesOfAGoalReachingAdd(
    DatabaseClient client,
    List<Entry> own,
    String zone,
  ) async {
    if (own.isEmpty) return const {};
    final newest = own.reduce(
      (a, b) => a.createdAt.isAfter(b.createdAt) ? a : b,
    );
    var reachedAGoal = false;
    for (final s in await _goals.find(client)) {
      final reachedAt = Goal.fromMap(s.key, s.value)?.reachedAt;
      if (reachedAt != null && !reachedAt.isBefore(newest.createdAt)) {
        reachedAGoal = true;
        break;
      }
    }
    if (!reachedAGoal) return const {};
    MilestoneEntry of(Entry e) => MilestoneEntry(
      id: e.id,
      saved: e.type == EntryType.saved,
      addedOn: Clock.localDateOf(e.createdAt, zone),
    );
    final day = Clock.localDateOf(newest.createdAt, zone);
    final withIt = milestonesReached([for (final e in own) of(e)], day);
    final without = milestonesReached([
      for (final e in own)
        if (e.id != newest.id) of(e),
    ], day);
    return withIt.difference(without);
  }

  // ------------------------------------------------------------- entries

  /// Every entry, newest day first; within a day, the newest added first.
  Future<List<Entry>> entries() async {
    final snaps = await _entries.find(
      _db,
      finder: Finder(
        sortOrders: [
          SortOrder('local_date', false),
          SortOrder('created_at', false),
        ],
      ),
    );
    return [for (final s in snaps) ?Entry.fromMap(s.key, s.value)];
  }

  Future<Entry?> entry(String id) async {
    final m = await _entries.record(id).get(_db);
    return m == null ? null : Entry.fromMap(id, m);
  }

  /// Adds a spend or a save. A save goes to [goalId] when it names an active
  /// goal (the Add sheet's choice with several goals), else to the goal a
  /// save goes to by default ([activeGoal]), if any; with [noGoal], to none
  /// (a save added again that had none stays so).
  ///
  /// With [repeat], the entry is the first of a repeat on that schedule, and
  /// the journal adds the next ones on their days (catchUpRepeats). [today]
  /// is then the phone's date (LocalDay): a repeat never adds a day before
  /// the one it was made on, even after a first entry dated earlier.
  ///
  /// In another currency than the journal's, it needs the [rate] typed: the
  /// amount is converted once, into the home currency, and that rate is kept
  /// as the last one for [currency] (feature 19). A repeat stays in the
  /// journal's currency for now (its later entries are made without a rate).
  Future<Entry> addEntry({
    required EntryType type,
    required int amountMinor,
    required String currency,
    required String localDate,
    SpendCategory? category,
    String? customCategory,
    Feeling? feeling,
    String note = '',
    String? goalId,
    bool noGoal = false,
    RepeatSchedule? repeat,
    String? today,
    Rate? rate,
    String? photo,
  }) async {
    // Out of a goal, within what it has: takeOut.
    if (photo != null && !ReceiptPhotos.isId(photo)) {
      throw ArgumentError.value(photo, "photo", "not a photo id");
    }
    if (type == EntryType.withdraw) {
      throw ArgumentError.value(type, 'type', 'a withdrawal goes through takeOut');
    }
    final now = _clock.nowUtc();
    final spend = type == EntryType.spent;
    if (spend && customCategory != null) await _checkCustom(customCategory);
    final repeatId = repeat == null ? null : _newId();
    final converted = await _converted(amountMinor, currency, rate);
    if (repeat != null && converted != null) {
      throw ArgumentError.value(currency, 'currency', "a repeat stays in the journal's currency");
    }
    final entry = Entry(
      id: _newId(),
      type: type,
      amountMinor: amountMinor,
      currency: currency,
      category: spend && customCategory == null ? category : null,
      customCategory: spend ? customCategory : null,
      feeling: spend ? feeling : null,
      note: note.trim(),
      goalId: spend || noGoal ? null : await _saveGoal(goalId),
      localDate: localDate,
      createdAt: now,
      updatedAt: now,
      repeatId: repeatId,
      rate: converted == null ? null : rate,
      convertedMinor: converted,
      photo: photo,
    );
    _check(entry);
    if (repeat == null) {
      await _db.transaction((txn) async {
        await _entries.record(entry.id).put(txn, entry.toMap());
        await _spendClearsNothingDay(txn, entry);
      });
    } else {
      final day = parseWireDate(today);
      if (day == null) throw ArgumentError.value(today, 'today');
      final started = wireDate(entry.date.isAfter(day) ? entry.date : day);
      final r = Repeat(
        id: repeatId!,
        type: type,
        amountMinor: entry.amountMinor,
        currency: currency,
        category: entry.category,
        // A category of your own repeats too (L38), checked above.
        customCategory: entry.customCategory,
        goalId: entry.goalId,
        note: entry.note,
        schedule: repeat,
        firstDate: entry.localDate,
        startedOn: started,
        madeThrough: started,
        createdAt: now,
        updatedAt: now,
      );
      _checkRepeat(r);
      await _db.transaction((txn) async {
        await _repeats.record(r.id).put(txn, r.toMap());
        await _entries.record(entry.id).put(txn, entry.toMap());
        await _spendClearsNothingDay(txn, entry);
      });
    }
    if (entry.rate != null) await _keepRate(currency, entry.rate!);
    await _advance(entry.goalId);
    notifyListeners();
    return entry;
  }

  /// Saves an edit. Spent ↔ Saved is allowed: a spend drops its goal, a save
  /// drops its category and feeling and goes to the goal chosen, else to
  /// the default goal, if it had none. A save moved to another goal moves
  /// only to an active one. A withdrawal stays one, out of the same goal,
  /// and at most what that goal has (its own amount counted back); nothing
  /// becomes one. A save can't go lower than [saveFloor], nor leave its goal
  /// while it has one ([LockedByTakeOut]). Its id, creation time, repeat and
  /// "added by a repeat" never change: an edit is for this entry only, never
  /// its repeat.
  ///
  /// Its currency may: in another currency than the journal's it needs a
  /// rate, and its amount is converted again (that entry only); back in the
  /// journal's currency it keeps no rate. Floors and limits compare home
  /// amounts.
  Future<Entry> updateEntry(Entry changed) async {
    final old = await entry(changed.id);
    if (old == null) throw StateError('no entry ${changed.id}');
    final withdraw = old.type == EntryType.withdraw;
    if (withdraw != (changed.type == EntryType.withdraw)) {
      throw ArgumentError.value(changed.type, 'type', 'a withdrawal stays one');
    }
    final converted = await _converted(changed.amountMinor, changed.currency, changed.rate);
    // Floors and limits are in the home currency.
    final changedHome = converted ?? changed.amountMinor;
    if (withdraw) {
      await _checkTakeOut(
        old.goalId!,
        changedHome,
        countedBack: old.homeMinor,
      );
    }
    // Money was taken out of this save's goal: it keeps at least that much.
    final floor = await saveFloor(old);
    if (floor > 0) {
      final staysThere =
          changed.type == EntryType.saved && changed.goalId == old.goalId;
      if (!staysThere || changedHome < floor) {
        throw LockedByTakeOut(old.goalId!);
      }
    }
    final spend = changed.type == EntryType.spent;
    var goalId = spend ? null : (withdraw ? old.goalId : changed.goalId);
    if (!spend && old.type == EntryType.spent) {
      goalId = await _saveGoal(changed.goalId);
    } else if (!spend && goalId != null && goalId != old.goalId) {
      goalId = await _saveGoal(goalId);
    }
    final custom = spend ? changed.customCategory : null;
    if (custom != null && custom != old.customCategory) await _checkCustom(custom);
    final updated = Entry(
      id: old.id,
      type: changed.type,
      amountMinor: changed.amountMinor,
      currency: changed.currency,
      category: spend && custom == null ? changed.category : null,
      customCategory: custom,
      feeling: spend ? changed.feeling : null,
      note: changed.note.trim(),
      goalId: goalId,
      localDate: changed.localDate,
      createdAt: old.createdAt,
      updatedAt: _clock.nowUtc(),
      repeatId: old.repeatId,
      auto: old.auto,
      rate: converted == null ? null : changed.rate,
      convertedMinor: converted,
      photo: changed.photo,
    );
    _check(updated);
    await _db.transaction((txn) async {
      await _entries.record(updated.id).put(txn, updated.toMap());
      // A spend now on a day noted "Nothing today" (feature 27).
      await _spendClearsNothingDay(txn, updated);
    });
    // A photo replaced or removed goes, once nothing names it any more.
    final oldPhoto = old.photo;
    if (oldPhoto != null && oldPhoto != updated.photo && !(await _namedPhotos()).contains(oldPhoto)) {
      await _dropPhoto(oldPhoto);
    }
    if (updated.rate != null) await _keepRate(updated.currency, updated.rate!);
    await _advance(old.goalId);
    if (updated.goalId != old.goalId) await _advance(updated.goalId);
    notifyListeners();
    return updated;
  }

  /// [amountMinor] of [currency] in the journal's home currency, or null when
  /// [currency] is the home one (a rate is then refused). Another currency
  /// needs a [rate], and a result from 1 minor unit to the 12-digit cap.
  Future<int?> _converted(int amountMinor, String currency, Rate? rate) async {
    final home = await this.currency();
    if (home == null || currency == home) {
      if (rate != null) {
        throw ArgumentError.value(rate, 'rate', 'only for another currency than the journal\'s');
      }
      return null;
    }
    if (rate == null) {
      throw ArgumentError.value(currency, 'currency', 'another currency needs a rate');
    }
    if (amountMinor <= 0) throw ArgumentError.value(amountMinor, 'amountMinor');
    final converted = toHomeMinor(
      amountMinor: amountMinor,
      currency: currency,
      home: home,
      rate: rate,
    );
    if (converted == null) {
      throw ArgumentError.value(amountMinor, 'amountMinor', 'out of range in $home');
    }
    return converted;
  }

  /// The last rate typed for [currency] (to fill in the next one), if any.
  Future<Rate?> lastRate(String currency) async {
    final rates = await _settings.record('rates').get(_db);
    return rates is Map ? Rate.fromMap(rates[currency]) : null;
  }

  Future<void> _keepRate(String currency, Rate rate) async {
    final record = _settings.record('rates');
    final rates = await record.get(_db);
    await record.put(_db, {
      if (rates is Map) ...rates.cast<String, Object?>(),
      currency: rate.toMap(),
    });
  }

  /// Deletes an entry; never a save its goal needs, because money was taken
  /// out of it ([LockedByTakeOut]). Its record is kept in memory, so Undo
  /// can put it back exactly ([restoreEntry]).
  Future<void> deleteEntry(String id) async {
    final record = await _entries.record(id).get(_db);
    final old = record == null ? null : Entry.fromMap(id, record);
    if (old != null && await saveFloor(old) > 0) {
      throw LockedByTakeOut(old.goalId!);
    }
    await _entries.record(id).delete(_db);
    if (old != null) _deleted[id] = _plain(record) as Map<String, Object?>;
    await _advance(old?.goalId);
    notifyListeners();
  }

  /// Puts back entry [id] after [deleteEntry] (Undo): the same record, so
  /// its id, day, times, repeat, rate and all are as they were, and a repeat
  /// never adds its day again (that day's entry is there, under its id).
  /// Nothing is moved, converted or kept as the last rate. A save goes back
  /// to its own goal, or to none, even if that goal was reached or ended
  /// since; on a goal that's still active, a band or the goal it now fills
  /// in is stamped, as for any save. Money taken out comes back only while
  /// its goal still has that much ([TakeOutTooLarge]): a goal never holds
  /// less than nothing. A [StateError] when there's nothing to put back:
  /// never deleted here, back already, or the journal was replaced or wiped
  /// since.
  /// Forgets entry [id]'s record kept for Undo once its message has closed:
  /// it can't be put back any more, and the person's words don't stay in
  /// memory. Its receipt photo goes then, and not before: Undo brings the
  /// photo back with the entry. Nothing when there's none.
  Future<void> forgetDeleted(String id) async {
    final record = _deleted.remove(id);
    if (record?['photo'] case final String photo when ReceiptPhotos.isId(photo)) {
      // Only when nothing else names it (never, as ids aren't shared).
      if (!(await _namedPhotos()).contains(photo)) await _dropPhoto(photo);
    }
  }

  Future<Entry> restoreEntry(String id) async {
    final record = _deleted[id];
    final entry = record == null ? null : Entry.fromMap(id, record);
    if (record == null || entry == null) {
      throw StateError('no deleted entry $id to put back');
    }
    if (await _entries.record(id).exists(_db)) {
      throw StateError('entry $id is in the journal');
    }
    _check(entry);
    final custom = entry.customCategory;
    if (custom != null) await _checkCustom(custom);
    if (entry.type == EntryType.withdraw) {
      final goalId = entry.goalId!;
      if (entry.homeMinor > await takeOutLimit(goalId)) {
        throw TakeOutTooLarge(goalId);
      }
    }
    await _db.transaction((txn) async {
      await _entries.record(id).put(txn, record);
      // A spend back on a day noted "Nothing today" takes its mark away,
      // as a new spend there does.
      await _spendClearsNothingDay(txn, entry);
    });
    _deleted.remove(id);
    await _advance(entry.goalId);
    notifyListeners();
    return entry;
  }

  // --------------------------------------------------------------- goals

  /// A new id for a record (a goal made on its screen).
  String newId() => _newId();

  /// Every active goal, oldest first, so Home's cards keep their places.
  /// One without Plus; with Plus several (decision 79), and those stay after
  /// Plus ends.
  Future<List<Goal>> activeGoals() => _activeGoalsIn(_db);

  Future<List<Goal>> _activeGoalsIn(DatabaseClient client) async {
    final snaps = await _goals.find(
      client,
      finder: Finder(
        filter: Filter.equals('status', GoalStatus.active.id),
        sortOrders: [SortOrder('created_at')],
      ),
    );
    return [for (final s in snaps) ?Goal.fromMap(s.key, s.value)];
  }

  /// The goal a new save goes to by default, if any: the active goal, or
  /// with several, the one last saved to (else the oldest).
  Future<Goal?> activeGoal() => _activeGoalIn(_db);

  /// [activeGoal] as [client] (the journal, or a transaction: a repeat's
  /// catch-up) reads it.
  Future<Goal?> _activeGoalIn(DatabaseClient client) async {
    final active = await _activeGoalsIn(client);
    if (active.length <= 1) return active.firstOrNull;
    final ids = {for (final g in active) g.id};
    final snaps = await _entries.find(
      client,
      finder: Finder(
        sortOrders: [
          SortOrder('local_date', false),
          SortOrder('created_at', false),
        ],
      ),
    );
    Entry? last;
    for (final snap in snaps) {
      final e = Entry.fromMap(snap.key, snap.value);
      if (e == null || e.type != EntryType.saved || !ids.contains(e.goalId)) continue;
      if (last == null || e.createdAt.isAfter(last.createdAt)) last = e;
    }
    final lastGoal = last?.goalId;
    return lastGoal == null
        ? active.first
        : active.firstWhere((g) => g.id == lastGoal);
  }

  /// The goal a save goes to: [chosen] when it names an active goal
  /// (anything else is refused), else the default ([activeGoal]).
  Future<String?> _saveGoal(String? chosen) async {
    if (chosen == null) return (await activeGoal())?.id;
    final g = await goal(chosen);
    if (g == null || g.status != GoalStatus.active) {
      throw ArgumentError.value(chosen, 'goalId', 'not an active goal');
    }
    return chosen;
  }

  /// Reached goals, the latest reached first (Me's Reached goals).
  Future<List<Goal>> reachedGoals() async {
    final reached = [
      for (final g in await goals())
        if (g.status == GoalStatus.reached) g,
    ];
    reached.sort(
      (a, b) => (b.reachedAt ?? b.updatedAt).compareTo(a.reachedAt ?? a.updatedAt),
    );
    return reached;
  }

  Future<Goal?> goal(String id) async {
    final m = await _goals.record(id).get(_db);
    return m == null ? null : Goal.fromMap(id, m);
  }

  /// A repeated save's goal ([Repeat.goalId]): that goal while it's active,
  /// else none. As [client] (the catch-up's transaction) reads it.
  Future<String?> _repeatGoalIn(DatabaseClient client, String? goalId) async {
    if (goalId == null) return null;
    final m = await _goals.record(goalId).get(client);
    final g = m == null ? null : Goal.fromMap(goalId, m);
    return g?.status == GoalStatus.active ? goalId : null;
  }

  /// Stores [goal]; a new target can reach it (the goal screens own the
  /// other rules). A goal becomes active beside another only with
  /// [allowAnother] (Plus, decision 79); a goal that's already active can
  /// always be edited, so goals kept after Plus ends stay editable.
  Future<void> putGoal(Goal goal, {bool allowAnother = false}) async {
    if (goal.targetMinor <= 0) {
      throw ArgumentError.value(goal.targetMinor, 'targetMinor');
    }
    if (goal.startMinor < 0) {
      throw ArgumentError.value(goal.startMinor, 'startMinor');
    }
    // Without Plus, one active goal at a time: a second one is refused,
    // whatever asks.
    if (goal.status == GoalStatus.active && !allowAnother) {
      final stored = await this.goal(goal.id);
      if (stored?.status != GoalStatus.active) {
        final others = [
          for (final g in await activeGoals())
            if (g.id != goal.id) g.id,
        ];
        if (others.isNotEmpty) {
          throw StateError('goal ${others.first} is already active');
        }
      }
    }
    // What was already saved can't go below what was taken out of it.
    final old = await this.goal(goal.id);
    if (old != null &&
        goal.startMinor < old.startMinor &&
        goal.startMinor < await startFloor(old)) {
      throw LockedByTakeOut(goal.id);
    }
    await _goals.record(goal.id).put(_db, goal.toMap());
    await _advance(goal.id);
    notifyListeners();
  }

  /// Every goal, ended and reached ones too, newest first.
  Future<List<Goal>> goals() async {
    final snaps = await _goals.find(
      _db,
      finder: Finder(sortOrders: [SortOrder('created_at', false)]),
    );
    return [for (final s in snaps) ?Goal.fromMap(s.key, s.value)];
  }

  /// The saves that name [goalId], and what was taken out of it, newest day
  /// first: the goal's own list.
  Future<List<Entry>> goalSaves(String goalId) async => [
    for (final e in await entries())
      if (e.type != EntryType.spent && e.goalId == goalId) e,
  ];

  /// A goal's progress: what was already saved, plus every save that names
  /// it, less what was taken out of it. It never goes below 0: a withdrawal
  /// is at most what the goal has, and nothing that makes up for one can be
  /// lowered or removed ([saveFloor], [startFloor]); the 0 here is only a
  /// safety net for a journal from elsewhere. A save in another currency
  /// counts at its home amount.
  Future<int> goalProgress(Goal goal) async {
    final sum = await _rawProgress(goal);
    return sum < 0 ? 0 : sum;
  }

  /// [goalProgress] before its safety net.
  Future<int> _rawProgress(Goal goal) async {
    var sum = goal.startMinor;
    for (final e in await goalSaves(goal.id)) {
      sum += e.type == EntryType.withdraw ? -e.homeMinor : e.homeMinor;
    }
    return sum;
  }

  /// The least [save] can be changed to while it stays in its goal, which
  /// can't go below 0 once money was taken out of it: 0 when it could go
  /// entirely (be deleted, moved, made a spend). 0 for anything else.
  Future<int> saveFloor(Entry save) async {
    final goalId = save.goalId;
    if (save.type != EntryType.saved || goalId == null) return 0;
    final g = await goal(goalId);
    if (g == null) return 0;
    final without = await _rawProgress(g) - save.homeMinor;
    return without >= 0 ? 0 : -without;
  }

  /// The least [goal]'s "already saved" can be changed to, for the same
  /// reason: 0 when nothing was taken out of it beyond its saves.
  Future<int> startFloor(Goal goal) async {
    final without = await _rawProgress(goal) - goal.startMinor;
    return without >= 0 ? 0 : -without;
  }

  /// Takes [amountMinor] out of [goalId]'s savings on [localDate]: at most
  /// what the goal has now (its progress). A goal stays reached (that's an
  /// event); its rainbow goes down by it. The pig says nothing about it.
  Future<Entry> takeOut({
    required String goalId,
    required int amountMinor,
    required String currency,
    required String localDate,
    String note = '',
  }) async {
    await _checkTakeOut(goalId, amountMinor);
    final now = _clock.nowUtc();
    final entry = Entry(
      id: _newId(),
      type: EntryType.withdraw,
      amountMinor: amountMinor,
      currency: currency,
      note: note.trim(),
      goalId: goalId,
      localDate: localDate,
      createdAt: now,
      updatedAt: now,
    );
    _check(entry);
    await _entries.record(entry.id).put(_db, entry.toMap());
    notifyListeners();
    return entry;
  }

  /// What [goalId] has to take out of: its progress, plus [countedBack] (an
  /// edited withdrawal's own amount).
  Future<int> takeOutLimit(String goalId, {int countedBack = 0}) async {
    final g = await goal(goalId);
    if (g == null) throw ArgumentError.value(goalId, 'goalId', 'no such goal');
    return await goalProgress(g) + countedBack;
  }

  Future<void> _checkTakeOut(
    String goalId,
    int amountMinor, {
    int countedBack = 0,
  }) async {
    final limit = await takeOutLimit(goalId, countedBack: countedBack);
    if (amountMinor > limit) {
      throw StateError('more than the goal has saved ($amountMinor > $limit)');
    }
  }

  /// Whether the celebration for reaching [goalId] was shown (it shows once).
  Future<bool> celebrated(String goalId) async =>
      await _settings.record('celebrated.$goalId').get(_db) == true;

  Future<void> markCelebrated(String goalId) async {
    await _settings.record('celebrated.$goalId').put(_db, true);
  }

  /// After a change that can move [goalId]'s progress (a save added, edited,
  /// moved or deleted, or the goal edited): a band, or the goal reached, is
  /// stamped the first time it completes, and never unstamped. A reached
  /// goal is no longer active, so the next save goes to another active goal,
  /// if any.
  /// Only the active goal moves: an ended goal is never stamped (so never
  /// celebrated), and a reached one is already complete.
  Future<void> _advance(String? goalId) async {
    if (goalId == null) return;
    final g = await goal(goalId);
    if (g == null || g.status != GoalStatus.active) return;
    final marks = advanceGoalMarks(
      bandReachedAt: g.bandReachedAt,
      reachedAt: g.reachedAt,
      progressMinor: await goalProgress(g),
      targetMinor: g.targetMinor,
      nowUtc: _clock.nowUtc(),
    );
    final status = marks.reachedAt != null ? GoalStatus.reached : g.status;
    if (marks.bandsJustReached.isEmpty &&
        !marks.justReached &&
        status == g.status) {
      return;
    }
    final now = _clock.nowUtc();
    await _goals
        .record(g.id)
        .put(
          _db,
          g
              .copyWith(
                bandReachedAt: marks.bandReachedAt,
                reachedAt: marks.reachedAt,
                status: status,
                updatedAt: now,
              )
              .toMap(),
        );
  }

  // ---------------------------------------------------------- categories

  /// Your own categories (Plus, decision 79), oldest first, hidden ones too.
  /// They're never deleted, only hidden.
  Future<List<CustomCategory>> customCategories() async {
    final snaps = await _categories.find(
      _db,
      finder: Finder(sortOrders: [SortOrder('created_at')]),
    );
    return [for (final s in snaps) ?CustomCategory.fromMap(s.key, s.value)];
  }

  /// A new id for a category of your own.
  String newCategoryId() => '${CustomCategory.idPrefix}${_newId()}';

  /// Stores [category]: its name trimmed, never empty, at most
  /// [categoryNameMax] characters, and not the name of another of your own
  /// (in any case; the screen also checks the built-ins' names).
  Future<void> putCustomCategory(CustomCategory category) async {
    if (!CustomCategory.isCustomId(category.id)) {
      throw ArgumentError.value(category.id, 'id');
    }
    final name = category.name.trim();
    if (name.isEmpty || name.characters.length > categoryNameMax) {
      throw ArgumentError.value(category.name, 'name');
    }
    final lower = name.toLowerCase();
    for (final c in await customCategories()) {
      if (c.id != category.id && c.name.toLowerCase() == lower) {
        throw StateError('a category named "$name" exists');
      }
    }
    await _categories
        .record(category.id)
        .put(_db, category.copyWith(name: name).toMap());
    notifyListeners();
  }

  /// The built-in categories hidden from the Add sheet (free for everyone).
  Future<Set<SpendCategory>> hiddenBuiltIns() async {
    final ids = await _settings.record('hidden_categories').get(_db);
    return {
      for (final id in ids is List ? ids : const []) ?SpendCategory.fromId(id),
    };
  }

  Future<void> setBuiltInHidden(SpendCategory category, bool hidden) async {
    final now = await hiddenBuiltIns();
    if (hidden) {
      now.add(category);
    } else {
      now.remove(category);
    }
    await _settings.record('hidden_categories').put(_db, [
      for (final c in SpendCategory.values)
        if (now.contains(c)) c.id,
    ]);
    notifyListeners();
  }

  /// Hides a category of your own from the Add sheet, or shows it again
  /// (free, like the built-ins'); its spends keep it either way.
  Future<void> setCustomHidden(String id, bool hidden) async {
    await _checkCustom(id);
    await _categories.record(id).update(_db, {'hidden': hidden});
    notifyListeners();
  }

  /// A spend goes only to a category of your own that exists.
  Future<void> _checkCustom(String id) async {
    if (!CustomCategory.isCustomId(id) ||
        !await _categories.record(id).exists(_db)) {
      throw ArgumentError.value(id, 'customCategory', 'no such category');
    }
  }


  // ------------------------------------------------------------- repeats

  /// Every repeat, stopped ones too, oldest first.
  Future<List<Repeat>> repeats() async {
    final snaps = await _repeats.find(
      _db,
      finder: Finder(sortOrders: [SortOrder('created_at')]),
    );
    return [for (final s in snaps) ?Repeat.fromMap(s.key, s.value)];
  }

  Future<Repeat?> repeat(String id) async {
    final m = await _repeats.record(id).get(_db);
    return m == null ? null : Repeat.fromMap(id, m);
  }

  /// Saves an edit to a repeat: its amount, category, note and schedule
  /// apply from its next entry on, and the entries it already added stay as
  /// they are. A new schedule never adds a second entry in the month (or
  /// week) that already has the old schedule's last one (skipAfterChange;
  /// a skip from an earlier change stays). Its type, currency, first day,
  /// start and creation time never change.
  Future<Repeat> updateRepeat(Repeat changed) async {
    final old = await repeat(changed.id);
    if (old == null) throw StateError('no repeat ${changed.id}');
    // A spend goes only to a category of your own that exists; the one it
    // already has stays, hidden or after Plus ended, as on any entry.
    final custom = old.type == EntryType.spent ? changed.customCategory : null;
    if (custom != null && custom != old.customCategory) await _checkCustom(custom);
    final skip = skipAfterChange(
      old: old.schedule,
      changed: changed.schedule,
      first: parseWireDate(old.firstDate)!,
      madeThrough: parseWireDate(old.madeThrough)!,
    );
    final earlier = parseWireDate(old.skipThrough);
    final updated = old.copyWith(
      amountMinor: changed.amountMinor,
      category: changed.category,
      customCategory: changed.customCategory,
      note: changed.note.trim(),
      schedule: changed.schedule,
      skipThrough: skip == null || (earlier != null && !skip.isAfter(earlier))
          ? null
          : wireDate(skip),
      updatedAt: _clock.nowUtc(),
    );
    _checkRepeat(updated);
    await _repeats.record(updated.id).put(_db, updated.toMap());
    notifyListeners();
    return updated;
  }

  /// Stops repeat [id] on [today] (the phone's date): it adds nothing more.
  /// The entries it added stay, and so does the repeat (hidden from the
  /// list), so they can still say what made them.
  Future<void> stopRepeat(String id, {required String today}) async {
    if (parseWireDate(today) == null) {
      throw ArgumentError.value(today, 'today');
    }
    final old = await repeat(id);
    if (old == null || !old.running) return;
    final stopped = old.copyWith(stoppedOn: today, updatedAt: _clock.nowUtc());
    await _repeats.record(id).put(_db, stopped.toMap());
    notifyListeners();
  }

  /// The catch-up running now, if any: a call during a run waits for it to
  /// end. Made per run, in the caller's zone (a future kept from when the
  /// journal opened would run the next catch-up in the zone that opened it).
  Future<List<Entry>>? _catchingUp;

  /// Adds each running repeat's entries for its days after the last day it
  /// dealt with, up to [today] (the phone's date, LocalDay), none older than
  /// a year (dueOccurrences). The app calls it at start, on resume and at
  /// midnight.
  ///
  /// An added entry copies its repeat's amount, category and note, has no
  /// feeling and is marked auto. A save goes to the goal its repeat's first
  /// entry went to, while that goal is active, else to none: never to a goal
  /// the person didn't pick (Add again's rule). Each day is written in one
  /// transaction with its repeat's "made through", and its id is its repeat
  /// and day: two runs at once add nothing twice, and a day whose entry was
  /// deleted never comes back. A [today] up to 2 days before "made through" (a trip across time
  /// zones) adds nothing and moves nothing. Further back, the clock was set
  /// ahead and put right: "made through" goes back to the repeat's latest
  /// entry on or before today (never before the day it was made), so it
  /// carries on instead of waiting for that false day. Returns what it
  /// added, oldest first.
  Future<List<Entry>> catchUpRepeats({required String today}) async {
    // One at a time: wait for the run in progress (its caller hears of its
    // errors), then run.
    for (var running = _catchingUp; running != null; running = _catchingUp) {
      try {
        await running;
      } on Object {
        // Reported to that run's caller.
      }
    }
    final run = _catchUp(today);
    _catchingUp = run;
    try {
      return await run;
    } finally {
      if (identical(_catchingUp, run)) _catchingUp = null;
    }
  }

  Future<List<Entry>> _catchUp(String today) async {
    final day = parseWireDate(today);
    if (day == null) throw ArgumentError.value(today, 'today');
    await _clockPutRight(today, day);
    final added = <Entry>[];
    for (final (planned, date) in dueOccurrences(await repeats(), day)) {
      final id = repeatEntryId(planned.id, date);
      final made = await _db.transaction((txn) async {
        // Read again here: the latest amount and note, and whether a run
        // already got this far.
        final m = await _repeats.record(planned.id).get(txn);
        final r = m == null ? null : Repeat.fromMap(planned.id, m);
        if (r == null || !r.running) return null;
        if (!date.isAfter(parseWireDate(r.madeThrough)!)) return null;
        Entry? entry;
        if (await _entries.record(id).get(txn) == null) {
          final now = _clock.nowUtc();
          final spend = r.type == EntryType.spent;
          entry = Entry(
            id: id,
            type: r.type,
            amountMinor: r.amountMinor,
            currency: r.currency,
            category: spend ? r.category : null,
            // Its own category stays, hidden or after Plus ended (L38).
            customCategory: spend ? r.customCategory : null,
            note: r.note,
            goalId: spend ? null : await _repeatGoalIn(txn, r.goalId),
            localDate: wireDate(date),
            createdAt: now,
            updatedAt: now,
            repeatId: r.id,
            auto: true,
          );
          _check(entry);
          await _entries.record(id).put(txn, entry.toMap());
        }
        final moved = r.copyWith(madeThrough: wireDate(date));
        await _repeats.record(r.id).put(txn, moved.toMap());
        return entry;
      });
      if (made != null) {
        added.add(made);
        // A save that reaches the goal ends it, so the next goes to none.
        await _advance(made.goalId);
      }
    }
    // Every running repeat has now dealt with today.
    await _db.transaction((txn) async {
      for (final s in await _repeats.find(txn)) {
        final r = Repeat.fromMap(s.key, s.value);
        if (r == null || !r.running) continue;
        if (day.isAfter(parseWireDate(r.madeThrough)!)) {
          final moved = r.copyWith(madeThrough: today);
          await _repeats.record(r.id).put(txn, moved.toMap());
        }
      }
    });
    if (added.isNotEmpty) notifyListeners();
    return added;
  }

  /// A clock that was set far ahead for a catch-up, then put right: each
  /// running repeat whose "made through" is further after [day] than any
  /// time zone explains goes back to its latest entry on or before [day],
  /// never before the day it was made, or to [day] when there's neither.
  /// The month (or week) that holds that latest entry stays skipped, so a
  /// schedule changed meanwhile adds no second entry in it. A schedule
  /// change's skip that far ahead goes. Without this, the repeat would add
  /// nothing until that false day came round.
  Future<void> _clockPutRight(String today, DateTime day) async {
    await _db.transaction((txn) async {
      for (final s in await _repeats.find(txn)) {
        final r = Repeat.fromMap(s.key, s.value);
        if (r == null || !r.running) continue;
        var fixed = r;
        if (clockWasAhead(parseWireDate(r.madeThrough)!, day)) {
          final latest = await _entries.findFirst(
            txn,
            finder: Finder(
              filter: Filter.and([
                Filter.equals('repeat_id', r.id),
                Filter.lessThanOrEquals('local_date', today),
              ]),
              sortOrders: [SortOrder('local_date', false)],
            ),
          );
          final latestDay = parseWireDate(
            latest?.value['local_date'] as String?,
          );
          var back = latestDay ?? day;
          final started = parseWireDate(r.startedOn)!;
          if (!started.isAfter(day) &&
              (latestDay == null || started.isAfter(latestDay))) {
            back = started;
          }
          final periodEndOfLatest = latestDay == null
              ? null
              : periodEnd(r.schedule.kind, latestDay);
          fixed =
              periodEndOfLatest != null && periodEndOfLatest.isAfter(back)
              ? fixed.copyWith(
                  madeThrough: wireDate(back),
                  skipThrough: wireDate(periodEndOfLatest),
                )
              : fixed.copyWith(madeThrough: wireDate(back), clearSkip: true);
        }
        // A skip from a schedule change made while the clock was ahead.
        final skipThrough = parseWireDate(fixed.skipThrough);
        if (skipThrough != null && skipFromClockAhead(skipThrough, day)) {
          fixed = fixed.copyWith(clearSkip: true);
        }
        if (fixed != r) await _repeats.record(r.id).put(txn, fixed.toMap());
      }
    });
  }

  // ---------------------------------------------------------------- wants

  /// The wait list (feature 35): every want, waiting or answered, in the
  /// order they went on it.
  Future<List<Want>> wants() async {
    final list = [
      for (final s in await _wants.find(_db)) ?Want.fromMap(s.key, s.value),
    ];
    list.sort((a, b) {
      final day = a.addedOn.compareTo(b.addedOn);
      if (day != 0) return day;
      final made = a.createdAt.compareTo(b.createdAt);
      return made != 0 ? made : a.id.compareTo(b.id);
    });
    return list;
  }

  /// The want [id], or null when there's none (or none this build reads).
  Future<Want?> want(String id) async {
    final m = await _wants.record(id).get(_db);
    return m == null ? null : Want.fromMap(id, m);
  }

  /// Puts [name] on the wait list on [today] (a wire date) for [waitDays]
  /// days: it asks on [today] + [waitDays]. An [ArgumentError] for a name
  /// empty or over [Want.nameMax] characters once trimmed, an amount not
  /// above 0 or over [maxAmountMinor], a currency this build doesn't list,
  /// another wait than [Want.waits], or a day that isn't one.
  Future<Want> addWant({
    required String name,
    int? amountMinor,
    required String currency,
    required int waitDays,
    required String today,
  }) async {
    final trimmed = name.trim();
    if (!Want.validName(trimmed)) throw ArgumentError.value(name, 'name');
    if (amountMinor != null &&
        (amountMinor <= 0 || amountMinor > maxAmountMinor)) {
      throw ArgumentError.value(amountMinor, 'amountMinor');
    }
    if (!supportedCurrencies.contains(currency)) {
      throw ArgumentError.value(currency, 'currency');
    }
    if (!Want.waits.contains(waitDays)) {
      throw ArgumentError.value(waitDays, 'waitDays');
    }
    final now = _clock.nowUtc();
    final want = Want(
      id: _newId(),
      name: trimmed,
      amountMinor: amountMinor,
      currency: currency,
      waitDays: waitDays,
      addedOn: _plusDays(today, 0),
      dueOn: _plusDays(today, waitDays),
      createdAt: now,
      updatedAt: now,
    );
    await _wants.record(want.id).put(_db, want.toMap());
    notifyListeners();
    return want;
  }

  /// "Ask me tomorrow": the waiting want [id] asks again the day after
  /// [today], and nothing else changes (nothing is counted). False when
  /// it's not there or was answered already.
  Future<bool> askWantTomorrow(String id, {required String today}) {
    final tomorrow = _plusDays(today, 1);
    return _answerWant(
      id,
      // Never on or before the day it was added (a clock set back).
      (w) => w.copyWith(
        dueOn: tomorrow.compareTo(w.addedOn) > 0
            ? tomorrow
            : _plusDays(w.addedOn, 1),
      ),
    );
  }

  /// "Let it go" on [today]: never asks again, and counts as let go that
  /// day. False when it's not there or was answered already.
  Future<bool> letWantGo(String id, {required String today}) {
    final day = _plusDays(today, 0);
    return _answerWant(
      id,
      (w) => w.copyWith(status: WantStatus.letGo, decidedOn: day),
    );
  }

  /// "Yes, add it": [entryId], the spend just saved for it, answered the
  /// waiting want [id] on [today]. False when it's not there or was
  /// answered already.
  Future<bool> wantAdded(
    String id, {
    required String entryId,
    required String today,
  }) {
    if (entryId.isEmpty) throw ArgumentError.value(entryId, 'entryId');
    final day = _plusDays(today, 0);
    return _answerWant(
      id,
      (w) => w.copyWith(
        status: WantStatus.added,
        decidedOn: day,
        entryId: entryId,
      ),
    );
  }

  /// The waiting want [id], changed by [change] (and stamped) in one
  /// transaction; false when it's not there or was answered already.
  Future<bool> _answerWant(String id, Want Function(Want) change) async {
    final now = _clock.nowUtc();
    final changed = await _db.transaction((txn) async {
      final m = await _wants.record(id).get(txn);
      final want = m == null ? null : Want.fromMap(id, m);
      if (want == null || !want.waiting) return false;
      await _wants
          .record(id)
          .put(txn, change(want).copyWith(updatedAt: now).toMap());
      return true;
    });
    if (changed) notifyListeners();
    return changed;
  }

  /// Takes the want [id] off the list for good. The want as it was, for
  /// Undo ([restoreWant]); null when there was none.
  Future<Want?> removeWant(String id) async {
    final m = await _db.transaction((txn) async {
      final m = await _wants.record(id).get(txn);
      if (m != null) await _wants.record(id).delete(txn);
      return m;
    });
    if (m == null) return null;
    notifyListeners();
    return Want.fromMap(id, m);
  }

  /// Undo of [removeWant]: [want] back, exactly as it was.
  Future<void> restoreWant(Want want) async {
    await _wants.record(want.id).put(_db, want.toMap());
    notifyListeners();
  }

  /// Every want let go with an amount (feature 35): the day it was let go
  /// and its amount in the journal's currency. One in another currency
  /// counts at that currency's last rate, and is left out without one (or
  /// when it converts to nothing). Summary and the monthly letter sum them
  /// by period; they're never part of Spent.
  Future<List<({String day, int homeMinor})>> letGoAmounts() async {
    final home = await currency() ?? 'USD';
    final rates = <String, Rate?>{};
    return [
      for (final w in await wants())
        if (w.status == WantStatus.letGo &&
            w.decidedOn != null &&
            w.amountMinor != null)
          if (w.currency == home)
            (day: w.decidedOn!, homeMinor: w.amountMinor!)
          else if (await _inHome(w, home, rates) case final minor?)
            (day: w.decidedOn!, homeMinor: minor),
    ];
  }

  Future<int?> _inHome(Want w, String home, Map<String, Rate?> rates) async {
    final rate = rates.containsKey(w.currency)
        ? rates[w.currency]
        : rates[w.currency] = await lastRate(w.currency);
    return rate == null
        ? null
        : toHomeMinor(
            amountMinor: w.amountMinor!,
            currency: w.currency,
            home: home,
            rate: rate,
          );
  }

  /// [day] (a wire date) [days] days later; an [ArgumentError] when [day]
  /// isn't a date.
  static String _plusDays(String day, int days) {
    final d = parseWireDate(day) ?? (throw ArgumentError.value(day, 'today'));
    return wireDate(DateTime(d.year, d.month, d.day + days));
  }

  // ----------------------------------------------------------- challenges

  /// The gentle challenge on (feature 41), or null.
  Future<ActiveChallenge?> activeChallenge() async =>
      ActiveChallenge.fromMap(await _settings.record('challenge').get(_db));

  /// The challenges done, in the order they were.
  Future<List<DoneChallenge>> challengesDone() async {
    final value = await _settings.record('challenges_done').get(_db);
    return value is List
        ? [for (final m in value) ?DoneChallenge.fromMap(m)]
        : const [];
  }

  /// Starts [kind] on [today] (a wire date). One at a time: a [StateError]
  /// while another is on.
  Future<void> startChallenge(ChallengeKind kind, {required String today}) async {
    if (parseWireDate(today) == null) {
      throw ArgumentError.value(today, 'today');
    }
    await _db.transaction((txn) async {
      final record = _settings.record('challenge');
      if (ActiveChallenge.fromMap(await record.get(txn)) != null) {
        throw StateError('a challenge is on');
      }
      await record.put(txn, ActiveChallenge(kind, today).toMap());
    });
    notifyListeners();
  }

  /// Stops the challenge on, silently: nothing records that it stopped.
  Future<void> stopChallenge() async {
    await _settings.record('challenge').delete(_db);
    notifyListeners();
  }

  /// The challenge on and its steps so far, worked out from the journal
  /// (never stored); null when none is on.
  Future<({ActiveChallenge challenge, int steps})?> challengeProgress() async {
    final on = await activeChallenge();
    if (on == null) return null;
    final facts = ChallengeFacts(
      entries: await entries(),
      nothingDays: await nothingDays(),
      wants: await wants(),
    );
    return (
      challenge: on,
      steps: challengeSteps(on.kind, startedOn: on.startedOn, facts: facts),
    );
  }

  /// When the challenge on has all its steps: done on [today], listed with
  /// the others, and no longer on, in one transaction. Its kind, once (for
  /// the pig's moment); null otherwise.
  Future<ChallengeKind?> finishChallenge({required String today}) async {
    if (parseWireDate(today) == null) {
      throw ArgumentError.value(today, 'today');
    }
    final progress = await challengeProgress();
    if (progress == null || progress.steps < progress.challenge.kind.target) {
      return null;
    }
    final kind = progress.challenge.kind;
    final finished = await _db.transaction((txn) async {
      // Still the same one on: another finish may have taken it.
      final on = ActiveChallenge.fromMap(
        await _settings.record('challenge').get(txn),
      );
      if (on != progress.challenge) return false;
      final value = await _settings.record('challenges_done').get(txn);
      final done = value is List
          ? [for (final m in value) ?DoneChallenge.fromMap(m)]
          : <DoneChallenge>[];
      await _settings.record('challenges_done').put(txn, [
        for (final d in done) d.toMap(),
        DoneChallenge(kind, today).toMap(),
      ]);
      await _settings.record('challenge').delete(txn);
      return true;
    });
    if (!finished) return null;
    notifyListeners();
    return kind;
  }

  // ---------------------------------------------------------------- all

  /// Erases every entry, goal, category of your own, repeat, want and
  /// journal setting on the phone, then every receipt photo and the entry
  /// sheet's draft.
  Future<void> wipe() async {
    await _db.transaction((txn) async {
      await _entries.delete(txn);
      await _goals.delete(txn);
      await _categories.delete(txn);
      await _repeats.delete(txn);
      await _wants.delete(txn);
      await _settings.delete(txn);
      // Still this format: an emptied journal isn't an older one.
      await _settings.record('format').put(txn, format);
    });
    _deleted.clear();
    await _photos?.wipe();
    await dropDraft();
    notifyListeners();
  }

  // ------------------------------------------------------------- backups

  /// The journal settings a backup carries (feature 21), by key, and every
  /// `celebrated.<goal id>`. Every key this store writes is either here or in
  /// [staysOnPhone] (a test reads this file to check), so whether a new
  /// setting travels is a choice, never an accident.
  static const travels = {
    'currency',
    'picks',
    'plan_minor',
    'onboarded',
    'reminder_offer',
    'hidden_categories',
    // Me → Your pig's switches, and the month whose letter was put away
    // (UX, 28 Nov): a restore in the same month doesn't show it again.
    'yesterday_feel_off',
    'letters_off',
    'letter_dismissed',
    // Home's "Added from your repeats" put away (E), so a restore doesn't
    // show those entries again; and the last rate per currency (#74), to
    // fill in the next one (UX, 28 Nov).
    'repeats_seen_at',
    'repeats_seen_ids',
    'rates',
    // Me → Money's Round-up saves (feature 28): a restore keeps the choice.
    'round_up_on',
    // The days noted "Nothing today" (feature 27): they're noted days, and
    // count in "You noted N days" after a restore as before it.
    'nothing_days',
    // The gentle milestones celebrated (feature 31): a restore never
    // celebrates one again.
    'milestones',
    // The gentle challenge on and the ones done (feature 41): a restore
    // keeps both; progress is worked out from the journal.
    'challenge',
    'challenges_done',
    // Category plans (feature 37).
    'category_plans',
  };

  static const _travelsPrefix = 'celebrated.';

  /// Journal settings that never leave this phone: today's "Not now" on
  /// Home's yesterday question, a one-day state (UX, 28 Nov); and the
  /// journal's format, this database's own (#74), never a backup's; and the
  /// year whose review Home's card was put away for, a seasonal state; and
  /// "Not today" on Home's reminder offer (the day and how many times), a
  /// one-day state like the yesterday question's (a restore may offer it
  /// again; "No thanks", here as reminder_offer, travels).
  static const staysOnPhone = {
    'yesterday_feel_hidden',
    'format',
    'year_review_hidden',
    'reminder_offer_later_day',
    'reminder_offer_later_count',
  };

  /// The stores a backup carries. A new store is a choice too: the test that
  /// classifies the settings checks every store this file opens.
  static const backedUpStores = {
    'entries',
    'goals',
    'categories',
    'repeats',
    // The wait list (feature 35, schema 5).
    'wants',
    'settings',
  };

  static bool travelsWith(String key) =>
      travels.contains(key) || key.startsWith(_travelsPrefix);

  /// Everything a backup carries of the journal, read in one transaction:
  /// every entry, goal, category of your own and repeat as this build
  /// writes them, and the settings that travel. A record [checkSnapshot] would refuse
  /// (one an older build left unreadable, a spend in a category that isn't
  /// there) stays out, so a backup made here always restores.
  Future<JournalSnapshot> snapshot() => _db.transaction((txn) async {
    final entries = await _entries.find(txn);
    final goals = await _goals.find(txn);
    final categories = {
      for (final s in await _categories.find(txn))
        s.key: ?_categoryRecord(s.key, s.value),
    };
    final repeats = await _repeats.find(txn);
    final wants = await _wants.find(txn);
    final settings = await _settings.find(txn);
    return JournalSnapshot(
      entries: {
        for (final s in entries)
          if (_entryRecord(s.key, s.value) case final m?
              when _categoryKnown(m, categories))
            s.key: m,
      },
      goals: {for (final s in goals) s.key: ?_goalRecord(s.key, s.value)},
      categories: categories,
      repeats: {
        for (final s in repeats)
          if (_repeatRecord(s.key, s.value) case final m?
              when _categoryKnown(m, categories))
            s.key: m,
      },
      wants: {for (final s in wants) s.key: ?_wantRecord(s.key, s.value)},
      settings: {
        for (final s in settings)
          if (_settingFits(s.key, s.value)) s.key: _plain(s.value),
      },
    );
  });

  /// [journal] (a [snapshot]) with the receipt photos a backup file carries
  /// (feature 43): newest first, by the entry's day and then the one written
  /// later, up to [maxBytes] of JPEG. Once one doesn't fit, it and every
  /// older one are left out and counted (strictly newest first, so the
  /// oldest are the ones left out). Those entries, and any whose photo file
  /// is gone, name no photo in the file. Nothing on the phone changes.
  ///
  /// The photos are measured, not read: the backup reads each one as the
  /// file is written ([BackupJpeg]), so only one is in memory at a time.
  /// [journal]'s own photos stay empty.
  Future<({JournalSnapshot journal, Map<String, BackupJpeg> photos, int leftOut})>
  photosForBackup(
    JournalSnapshot journal, {
    int maxBytes = backupPhotosMaxBytes,
  }) async {
    final withPhoto = <Entry>[
      for (final MapEntry(:key, :value) in journal.entries.entries)
        if (Entry.fromMap(key, value) case final e? when e.photo != null) e,
    ]..sort((x, y) {
        final byDay = y.localDate.compareTo(x.localDate);
        if (byDay != 0) return byDay;
        final byWritten = y.createdAt.compareTo(x.createdAt);
        return byWritten != 0 ? byWritten : x.id.compareTo(y.id);
      });
    final photos = <String, BackupJpeg>{};
    final without = <String>{};
    var total = 0;
    var leftOut = 0;
    var full = false;
    for (final e in withPhoto) {
      final id = e.photo!;
      if (photos.containsKey(id)) continue;
      if (full) {
        leftOut += 1;
        without.add(e.id);
        continue;
      }
      final jpeg = await photoForBackup(id);
      if (jpeg == null) {
        without.add(e.id);
      } else if (total + jpeg.length > maxBytes) {
        full = true;
        leftOut += 1;
        without.add(e.id);
      } else {
        total += jpeg.length;
        photos[id] = jpeg;
      }
    }
    return (
      // Derived, not rebuilt: every part but the entries' photo names (and
      // the photos, which are the file's own) goes as it is.
      journal: journal.copyWith(
        entries: {
          for (final MapEntry(:key, :value) in journal.entries.entries)
            key: without.contains(key) ? ({...value}..remove('photo')) : value,
        },
        photos: const {},
      ),
      photos: photos,
      leftOut: leftOut,
    );
  }

  /// [snapshot] as this store would write it. A [FormatException] for
  /// anything it never writes: an entry, goal or category of your own it
  /// can't read or would refuse, a spend in a category of your own the
  /// backup doesn't carry, two of your own with the same name, a repeat it
  /// can't read or would refuse, a setting that doesn't travel or holds the
  /// wrong kind of value. Several active goals are fine (#47: Plus allows
  /// them, and a backup carries them all).
  static JournalSnapshot checkSnapshot(JournalSnapshot snapshot) {
    final categories = <String, Map<String, Object?>>{};
    final names = <String>{};
    for (final MapEntry(:key, :value) in snapshot.categories.entries) {
      final record =
          _categoryRecord(key, value) ??
          (throw FormatException('category $key'));
      if (!names.add((record['name']! as String).toLowerCase())) {
        throw FormatException('two categories named ${record['name']}');
      }
      categories[key] = record;
    }
    // The receipt photos (feature 43): each under a photo id, a JPEG with no
    // metadata, as this build saves them.
    final photos = <String, Uint8List>{};
    for (final MapEntry(:key, :value) in snapshot.photos.entries) {
      if (!ReceiptPhotos.isId(key) || jpegMetadataSegments(value).isNotEmpty) {
        throw FormatException('photo $key');
      }
      photos[key] = value;
    }
    final entries = <String, Map<String, Object?>>{};
    for (final MapEntry(:key, :value) in snapshot.entries.entries) {
      final record =
          _entryRecord(key, value) ?? (throw FormatException('entry $key'));
      if (!_categoryKnown(record, categories)) {
        throw FormatException('entry $key: no such category');
      }
      // A photo the snapshot doesn't hold: the entry comes back without one.
      if (record['photo'] case final Object id when !photos.containsKey(id)) {
        record.remove('photo');
      }
      entries[key] = record;
    }
    // A photo no entry names isn't kept.
    final named = {for (final e in entries.values) e['photo']};
    photos.removeWhere((id, _) => !named.contains(id));
    final goals = <String, Map<String, Object?>>{};
    for (final MapEntry(:key, :value) in snapshot.goals.entries) {
      goals[key] =
          _goalRecord(key, value) ?? (throw FormatException('goal $key'));
    }
    final repeats = <String, Map<String, Object?>>{};
    for (final MapEntry(:key, :value) in snapshot.repeats.entries) {
      final record =
          _repeatRecord(key, value) ?? (throw FormatException('repeat $key'));
      if (!_categoryKnown(record, categories)) {
        throw FormatException('repeat $key: no such category');
      }
      repeats[key] = record;
    }
    final wants = <String, Map<String, Object?>>{};
    for (final MapEntry(:key, :value) in snapshot.wants.entries) {
      wants[key] =
          _wantRecord(key, value) ?? (throw FormatException('want $key'));
    }
    final settings = <String, Object?>{};
    for (final MapEntry(:key, :value) in snapshot.settings.entries) {
      if (!_settingFits(key, value)) throw FormatException('setting $key');
      settings[key] = _plain(value);
    }
    return JournalSnapshot(
      entries: entries,
      goals: goals,
      categories: categories,
      repeats: repeats,
      wants: wants,
      settings: settings,
      photos: photos,
    );
  }

  /// A category of your own as this store writes it ([putCustomCategory]'s
  /// rules: your own id, a name trimmed, not empty, at most
  /// [categoryNameMax] characters), or null.
  static Map<String, Object?>? _categoryRecord(
    String id,
    Map<String, Object?> m,
  ) {
    final category = CustomCategory.fromMap(id, m);
    if (category == null) return null;
    final name = category.name.trim();
    if (name.isEmpty || name.characters.length > categoryNameMax) return null;
    return category.copyWith(name: name).toMap();
  }

  /// Whether an entry's or a repeat's category of your own, if it has one,
  /// is in [categories] (a spend goes only to one that exists).
  static bool _categoryKnown(
    Map<String, Object?> entry,
    Map<String, Map<String, Object?>> categories,
  ) {
    final id = entry['category'];
    return !CustomCategory.isCustomId(id) || categories.containsKey(id);
  }

  /// The entry as this store writes it, or null for one it can't read, would
  /// refuse, or can't show: a currency this build doesn't list (its money
  /// can't be formatted) or an amount over [maxAmountMinor] (its edit sheet
  /// can't open), at home too (#74: the store never converts past it).
  static Map<String, Object?>? _entryRecord(String id, Map<String, Object?> m) {
    final entry = id.isEmpty ? null : Entry.fromMap(id, m);
    if (entry == null ||
        !supportedCurrencies.contains(entry.currency) ||
        entry.amountMinor > maxAmountMinor ||
        entry.homeMinor > maxAmountMinor) {
      return null;
    }
    try {
      _check(entry);
    } on ArgumentError {
      return null;
    }
    // Its receipt photo's id, if it has one: the backup file carries the
    // photo when it fits (photosForBackup), and a restore drops an id whose
    // photo isn't there (checkSnapshot).
    return entry.toMap();
  }

  /// The repeat as this store writes it, or null for one it can't read,
  /// would refuse, or can't show: a currency this build doesn't list or an
  /// amount over [maxAmountMinor].
  static Map<String, Object?>? _repeatRecord(String id, Map<String, Object?> m) {
    final repeat = id.isEmpty ? null : Repeat.fromMap(id, m);
    if (repeat == null ||
        !supportedCurrencies.contains(repeat.currency) ||
        repeat.amountMinor > maxAmountMinor) {
      return null;
    }
    try {
      _checkRepeat(repeat);
    } on ArgumentError {
      return null;
    }
    return repeat.toMap();
  }

  /// The want as this store writes it (feature 35), or null for one it
  /// can't read, would refuse, or can't show: a currency this build
  /// doesn't list or an amount over [maxAmountMinor].
  static Map<String, Object?>? _wantRecord(String id, Map<String, Object?> m) {
    final want = Want.fromMap(id, m);
    if (want == null ||
        !supportedCurrencies.contains(want.currency) ||
        (want.amountMinor ?? 0) > maxAmountMinor) {
      return null;
    }
    return want.toMap();
  }

  /// The goal as this store writes it, or null for one it can't read or
  /// can't show (a target or a start over [maxAmountMinor]).
  static Map<String, Object?>? _goalRecord(String id, Map<String, Object?> m) {
    final goal = id.isEmpty ? null : Goal.fromMap(id, m);
    if (goal == null ||
        goal.targetMinor > maxAmountMinor ||
        goal.startMinor > maxAmountMinor) {
      return null;
    }
    return goal.toMap();
  }

  /// Replaces the whole journal with [snapshot] (a restore): every entry, goal,
  /// repeat, want and travelling setting goes, and the snapshot's take their place,
  /// stamps and all, so a restored rainbow doesn't celebrate again. All of it
  /// is checked first ([checkSnapshot]: nothing is touched on a
  /// [FormatException]); the writing is one transaction, so a failure halfway
  /// leaves the journal exactly as it was. Settings that stay on the phone are
  /// kept. The receipt photos (feature 43) are written before the journal and
  /// swept after: the folder ends up holding the snapshot's photos and no
  /// others, and a failure at any step leaves the old journal's photos.
  Future<void> replaceWith(
    JournalSnapshot snapshot, {
    @visibleForTesting Future<void> Function()? midway,
  }) async {
    final checked = checkSnapshot(snapshot);
    final photos = _photos;
    // No photo folder here: the entries come back without their photos.
    final entries = photos != null
        ? checked.entries
        : {
            for (final MapEntry(:key, :value) in checked.entries.entries)
              key: ({...value}..remove('photo')),
          };
    try {
      // The snapshot's receipt photos first, each whole or not at all
      // (ReceiptPhotos.save). An id is a random uuid and a photo is never
      // changed in place, so a photo already here under the same id is the
      // same photo.
      if (photos != null) {
        for (final MapEntry(:key, :value) in checked.photos.entries) {
          await photos.save(key, value);
        }
      }
      await _write(checked, entries, midway);
    } on Object {
      // Nothing of the snapshot's stays: the journal is as it was, and so
      // are its photos (the next start's sweep, if this fails too).
      try {
        await photos?.keepOnly(await _namedPhotos());
      } on Object {
        // The sweep takes them.
      }
      rethrow;
    }
    // Undo of a delete from before belongs to the journal that was replaced.
    _deleted.clear();
    // So does a draft (an edit's entry may be gone), and the photos it kept.
    await dropDraft();
    // The photo folder is replaced too: the old journal's photos go, and
    // only the snapshot's stay.
    try {
      await photos?.keepOnly(await _namedPhotos());
    } on Object {
      // The next start's sweep takes them.
    }
    notifyListeners();
  }

  /// [replaceWith]'s one transaction: everything that travels goes, and
  /// [checked]'s takes its place, with [entries] for its entries.
  Future<void> _write(
    JournalSnapshot checked,
    Map<String, Map<String, Object?>> entries,
    Future<void> Function()? midway,
  ) async {
    await _db.transaction((txn) async {
      await _entries.delete(txn);
      await _goals.delete(txn);
      await _categories.delete(txn);
      await _repeats.delete(txn);
      await _wants.delete(txn);
      for (final s in await _settings.find(txn)) {
        if (travelsWith(s.key)) await _settings.record(s.key).delete(txn);
      }
      await midway?.call();
      for (final MapEntry(:key, :value) in checked.categories.entries) {
        await _categories.record(key).put(txn, value);
      }
      for (final MapEntry(:key, :value) in entries.entries) {
        await _entries.record(key).put(txn, value);
      }
      for (final MapEntry(:key, :value) in checked.goals.entries) {
        await _goals.record(key).put(txn, value);
      }
      for (final MapEntry(:key, :value) in checked.repeats.entries) {
        await _repeats.record(key).put(txn, value);
      }
      for (final MapEntry(:key, :value) in checked.wants.entries) {
        await _wants.record(key).put(txn, value);
      }
      for (final MapEntry(:key, :value) in checked.settings.entries) {
        await _settings.record(key).put(txn, value);
      }
    });
  }

  static bool _settingFits(String key, Object? value) => switch (key) {
    'currency' => supportedCurrencies.contains(value),
    'picks' => value is List && value.every((p) => p is String),
    'plan_minor' => value is int && value > 0 && value <= maxAmountMinor,
    'onboarded' || 'reminder_offer' => value is bool,
    // Me → Your pig's switches (kept as "off"), and the month (YYYY-MM)
    // whose letter was put away.
    'yesterday_feel_off' || 'letters_off' => value is bool,
    'letter_dismissed' => value is String && _wireMonth.hasMatch(value),
    // Home's repeats card put away (E): when (UTC), and the entries it
    // showed ahead of a clock set forward.
    'repeats_seen_at' => value is String && DateTime.tryParse(value) != null,
    'repeats_seen_ids' =>
      value is List && value.every((id) => id is String && id.isNotEmpty),
    // The last rate per currency (#74): ones this build reads, for
    // currencies it lists.
    'rates' =>
      value is Map &&
          value.entries.every(
            (r) =>
                supportedCurrencies.contains(r.key) &&
                Rate.fromMap(r.value) != null,
          ),
    'hidden_categories' =>
      value is List && value.every((id) => SpendCategory.fromId(id) != null),
    // Me → Money's Round-up saves (feature 28), kept as "on".
    'round_up_on' => value is bool,
    // The days noted "Nothing today" (feature 27): real days, each once.
    'nothing_days' =>
      value is List &&
          value.every((day) => day is String && parseWireDate(day) != null) &&
          value.toSet().length == value.length,
    // The gentle milestones celebrated (feature 31): known ones, each once.
    'milestones' =>
      value is List &&
          value.every((id) => Milestone.fromId(id) != null) &&
          value.toSet().length == value.length,
    // The gentle challenge on, and the ones done (feature 41).
    'challenge' => ActiveChallenge.fromMap(value) != null,
    'challenges_done' =>
      value is List && value.every((d) => DoneChallenge.fromMap(d) != null),
    // Category plans (feature 37): a known category each, a plan above 0
    // and at most the cap.
    'category_plans' =>
      value is Map &&
          value.entries.every(
            (p) =>
                _planCategory(p.key) &&
                p.value is int &&
                (p.value as int) > 0 &&
                (p.value as int) <= maxAmountMinor,
          ),
    _ =>
      key.startsWith(_travelsPrefix) &&
          key.length > _travelsPrefix.length &&
          value is bool,
  };

  static final _wireMonth = RegExp(r'^\d{4}-(0[1-9]|1[0-2])$');

  /// [value] as plain JSON: the store hands out read-only lists and maps.
  static Object? _plain(Object? value) => switch (value) {
    final List<Object?> list => [for (final v in list) _plain(v)],
    final Map<String, Object?> map => {
      for (final MapEntry(:key, :value) in map.entries) key: _plain(value),
    },
    _ => value,
  };

  Future<void> close() => _db.close();

  static void _check(Entry e) {
    if (e.amountMinor <= 0) {
      throw ArgumentError.value(e.amountMinor, 'amountMinor');
    }
    if (e.date.isAfter(DateTime(9999))) {
      throw ArgumentError.value(e.localDate, 'localDate');
    }
    if (e.type == EntryType.spent &&
        e.category == null &&
        e.customCategory == null) {
      throw ArgumentError('a spend needs a category');
    }
    if (e.type == EntryType.withdraw && e.goalId == null) {
      throw ArgumentError('a withdrawal is out of a goal');
    }
    if (e.note.characters.length > maxNoteLength) {
      throw ArgumentError('the note is over $maxNoteLength characters');
    }
  }

  static void _checkRepeat(Repeat r) {
    // A spend or a save: never any other kind of entry repeats.
    if (r.type != EntryType.spent && r.type != EntryType.saved) {
      throw ArgumentError.value(r.type, 'type');
    }
    if (r.amountMinor <= 0) {
      throw ArgumentError.value(r.amountMinor, 'amountMinor');
    }
    if (!r.schedule.isValid) {
      throw ArgumentError.value(r.schedule, 'schedule');
    }
    if (r.type == EntryType.spent && r.categoryId == null) {
      throw ArgumentError('a repeating spend needs a category');
    }
    if (r.note.characters.length > maxNoteLength) {
      throw ArgumentError('the note is over $maxNoteLength characters');
    }
  }
}

/// Refused: a save, or a goal's "already saved", can't be lowered or taken
/// out of its goal below what was taken out of it (the goal would hold less
/// than nothing). The screens say which goal: change or remove that
/// withdrawal first.
class LockedByTakeOut implements Exception {
  const LockedByTakeOut(this.goalId);

  final String goalId;

  @override
  String toString() => 'LockedByTakeOut($goalId)';
}

/// Refused: money taken out of a goal can't come back (Undo after a delete)
/// while the goal holds less than it now: the goal would hold less than
/// nothing. The screens say so.
class TakeOutTooLarge implements Exception {
  const TakeOutTooLarge(this.goalId);

  final String goalId;

  @override
  String toString() => 'TakeOutTooLarge($goalId)';
}

/// The journal was written by a newer Piggybow, in a later
/// [JournalStore.format]: the app asks for an update instead of opening it.
class JournalTooNew implements Exception {
  const JournalTooNew(this.format);

  /// The journal's own format.
  final int format;

  @override
  String toString() => 'JournalTooNew($format)';
}
