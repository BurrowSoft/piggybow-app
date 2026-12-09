import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/action_snack.dart';
import '../../core/adaptive_choice.dart';
import '../../core/button_label.dart';
import '../../core/chip_label.dart';
import '../../core/clock.dart';
import '../../core/fit_text.dart';
import '../../core/focus_ring.dart';
import '../../core/line_breaks.dart';
import '../../core/menu_item.dart';
import '../../core/reveal_focused.dart';
import '../../core/segment_label.dart';
import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../journal/category.dart';
import '../../journal/entry.dart';
import '../../journal/entry_draft.dart';
import '../../journal/goal.dart';
import '../../journal/journal_store.dart';
import '../../journal/note_suggestions.dart';
import '../../journal/quick_amounts.dart';
import '../../journal/receipt_picker.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../l10n/platform_text.dart';
import '../../money/currency.dart';
import '../../money/money.dart';
import '../../money/rate.dart';
import '../../pig/pig_mood.dart' show PigReaction;
import '../../repeat/repeat.dart';
import '../../router.dart';
import '../../session/session_scope.dart';
import '../../summary/noted_days.dart';
import '../../theme/theme.dart';
import '../../wants/want.dart';
import '../currency/currency_picker.dart';
import '../plus/plus_screen.dart';
import '../repeat/repeat_choice.dart';
import 'add_again.dart';
import 'added_snack.dart';
import 'category_grid.dart';
import 'receipt_viewer.dart';
import 'save_haptics.dart';
import 'undo_delete.dart';

/// Opens the Add sheet on [start] (Spent unless said), or the Edit sheet for
/// [editing], on the root navigator: full height over the tab bar, so no
/// tab can be switched under a half-finished entry. True when something
/// was saved, deleted or added again; after an add, "Added" shows (and is
/// read out) on the caller's own Scaffold, under its + (each tab has its
/// own messenger), after a spend with the round-up offer when there's one
/// (sayAdded, feature 28); after Add again today, "Added again for today";
/// and after a delete, "Deleted." with Undo. [prefill] starts a new spend
/// with an amount and a note (the wait list's "Yes, add it", feature 35),
/// and [wantId] names that want: an add answers it, before "Added" shows.
/// The want is kept with a draft like the fields are, so a sheet a photo
/// pick left still answers it when it comes back (restoreDraft).
Future<bool> showEntrySheet(
  BuildContext context, {
  EntryType start = EntryType.spent,
  Entry? editing,
  String? goalId,
  EntryDraft? draft,
  EntryPrefill? prefill,
  String? wantId,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final services = context.services;
  final today = services.localDay.todayWire;
  final locale = context.readSession.device.localeName;
  // After a key, where the focus goes once a message with Undo or Save
  // closes (F-UNDO-1): the row this entry has on screen and the ones next to
  // it, and the control the sheet opened from.
  final around = editing == null ? null : rowsAround(context, editing.id);
  final back = usedByKeys() ? FocusManager.instance.primaryFocus : null;
  final result = await showModalBottomSheet<Object>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    // The sheet is a semantics boundary of its own. A dialog or menu over it
    // (Repeat, the date, Delete) hides it from TalkBack, and the keyboard can
    // finish closing meanwhile, which moves Add down. Flutter still updates
    // the nodes under a boundary while they're hidden; with none between the
    // sheet and its route, it drops that move, and Add's node stays where
    // Add was above the keyboard.
    builder: (_) => Semantics(
      container: true,
      // Each control keeps a node of its own: nothing merges into this one.
      explicitChildNodes: true,
      child: EntrySheet(
        start: start,
        editing: editing,
        goalId: goalId,
        draft: draft,
        prefill: prefill,
        wantId: editing == null ? wantId : null,
      ),
    ),
  );
  // The edit sheet's menu: the entry as saved, added again today (any
  // change not saved is left, as when the sheet is closed).
  if (result is _AddAgain && editing != null) {
    await addAgainAndSay(
      services,
      editing,
      messenger: messenger,
      l10n: l10n,
      focusAfter: ActionSnackFocus(
        used: [?around?.row],
        back: back,
        otherwise: [?around?.row],
      ),
    );
    return true;
  }
  if (result is EntryDeleted) {
    sayDeleted(
      services,
      result,
      messenger: messenger,
      l10n: l10n,
      focusAfter: ActionSnackFocus(
        used: [?around?.row],
        back: back,
        otherwise: [?around?.below, ?around?.above],
      ),
    );
    return true;
  }
  if (result is _WaitedInstead) {
    sayWaitedInstead(
      services,
      result.want,
      messenger: messenger,
      l10n: l10n,
      focusAfter: ActionSnackFocus(back: back),
    );
    return true;
  }
  if (result is _Added && editing == null) {
    // Nothing when the want went or was answered meanwhile (wantAdded).
    if (wantId != null) {
      await services.journal.wantAdded(wantId, entryId: result.entry.id, today: today);
    }
    // A happy moment, maybe: the 30th noted day asks for a rating.
    unawaited(_askOnNotedDay(services));
    await sayAdded(
      services,
      result.entry,
      messenger: messenger,
      l10n: l10n,
      locale: locale,
      focusAfter: ActionSnackFocus(back: back),
    );
    return true;
  }
  return result == true;
}

/// A happy moment: the 30th day with something noted asks for the store's
/// rating (rating_prompt.dart), once no entry sheet is left on screen. Only
/// a prompt: any failure is quiet.
Future<void> _askOnNotedDay(AppServices services) async {
  try {
    await entrySheetsGone();
    final entries = await services.journal.entries();
    await services.rating.entryAdded(notedDays: ownNotedDaysEver(entries));
  } on Object {
    // Nothing to say.
  }
}

/// What the edit sheet answers when its menu's "Add again today" is chosen.
class _AddAgain {
  const _AddAgain();
}

/// What the Add sheet answers after an add: the entry, as stored.
class _Added {
  const _Added(this.entry);

  final Entry entry;
}

/// What the Add sheet answers after "Wait a day instead": the want it put
/// on the wait list, nothing in the journal.
class _WaitedInstead {
  const _WaitedInstead(this.want);

  final Want want;
}

/// "On your wait list. I'll ask you tomorrow.", with Undo, which takes the want
/// off the list again (and nothing else: the sheet stays closed).
void sayWaitedInstead(
  AppServices services,
  Want want, {
  required ScaffoldMessengerState? messenger,
  required AppLocalizations l10n,
  ActionSnackFocus focusAfter = const ActionSnackFocus(),
}) {
  final shown = messenger;
  if (shown == null || !shown.mounted) return;
  unawaited(
    showActionSnack(
      shown,
      key: ValueKey('want-waited-${want.id}'),
      lines: [l10n.addWaitInsteadDone],
      action: l10n.undo,
      actionId: 'add-wait-undo',
      onAction: () => services.journal.removeWant(want.id),
      focusAfter: focusAfter,
    ),
  );
}

/// The wait list's name for a spend sent there from the Add sheet: its
/// note, else its category's name. Line breaks become spaces and runs of
/// spaces one; over [Want.nameMax] characters (as the person sees them) it
/// keeps one fewer and ends with "…". Null when there is no name.
String? waitNameFor(String note, String? category) {
  String clean(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
  var name = clean(note);
  if (name.isEmpty) name = clean(category ?? '');
  if (name.isEmpty) return null;
  final chars = name.characters;
  if (chars.length <= Want.nameMax) return name;
  return '${chars.take(Want.nameMax - 1).toString().trimRight()}…';
}

/// Entry sheets up now: a reminder tapped while one is opens no other.
final _sheetsOpen = ValueNotifier<int>(0);

/// Whether an entry sheet (adding or editing) is up.
bool get entrySheetOpen => _sheetsOpen.value > 0;

/// Completes once no entry sheet is up, its closing slide included: a
/// sheet's State goes only once its route has.
Future<void> entrySheetsGone() {
  if (!entrySheetOpen) return Future<void>.value();
  final gone = Completer<void>();
  void check() {
    if (entrySheetOpen) return;
    _sheetsOpen.removeListener(check);
    gone.complete();
  }

  _sheetsOpen.addListener(check);
  return gone.future;
}

/// What a new entry starts with besides its type: an amount (in
/// [currency]) and a note.
class EntryPrefill {
  const EntryPrefill({this.amountMinor, required this.currency, this.note = ''});

  final int? amountMinor;
  final String currency;
  final String note;
}

/// A full-height sheet: Spent or Saved, the amount, a spend's category and
/// feeling (or a save's goal), a note and the day.
class EntrySheet extends StatefulWidget {
  const EntrySheet({
    super.key,
    this.start = EntryType.spent,
    this.editing,
    this.goalId,
    this.draft,
    this.prefill,
    this.wantId,
  });

  final EntryType start;
  final Entry? editing;

  /// A new save's goal to start with (a goal's own Add savings).
  final String? goalId;

  /// The sheet as a photo pick left it when Android closed the app
  /// (restoreDraft): its fields and photos again.
  final EntryDraft? draft;

  /// A new entry's amount and note to start with; never for an edit.
  final EntryPrefill? prefill;

  /// The want a new spend answers ("Yes, add it"), kept with a draft.
  final String? wantId;

  @override
  State<EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<EntrySheet> {
  late EntryType _type = widget.draft?.type ?? widget.editing?.type ?? widget.start;
  final _amount = TextEditingController();
  final _note = TextEditingController();

  /// A spend's category: a built-in, or one of your own (one or the other).
  SpendCategory? _category;
  String? _custom;
  Feeling? _feeling;

  /// The built-ins hidden from the sheet, and your own categories (oldest
  /// first): what the grid offers (offeredCategories).
  Set<SpendCategory> _hidden = const {};
  List<CustomCategory> _customs = const [];
  AppServices? _services;

  /// The entry's currency: the journal's (home) currency for a new entry,
  /// or another one picked with the currency chip (feature 19). Null until
  /// the journal's currency and today are read.
  String? _currency;

  /// The journal's home currency; null until read.
  String? _home;

  /// In another currency: the rate, typed one way or the other. The flip
  /// keeps what was typed each way.
  final _rate = TextEditingController();
  RateDirection _direction = RateDirection.toHome;
  final _rateTyped = <RateDirection, String>{};

  /// The journal's entries, for the quick amounts (adding only) and the
  /// note's suggestions.
  List<Entry> _entries = const [];

  /// The note was typed in this sheet: its suggestions show (never for a
  /// note an edit only opened with).
  bool _noteTyped = false;
  DateTime? _date;
  DateTime? _today;
  String? _goalName;

  /// The active goals, oldest first, and the goal a save goes to. With two
  /// or more (Plus, decision 79) the sheet lets the person choose.
  List<Goal> _goals = const [];
  String? _goalId;

  /// A save's goal can be chosen: two or more active goals, and the entry
  /// isn't a save already kept by a goal that's no longer active (reached
  /// or ended: it stays there).
  bool get _goalChoice =>
      _goals.length >= 2 &&
      (_goalId == null || _goals.any((g) => g.id == _goalId));

  /// An edited entry can be added again today (its menu offers it).
  bool _canAddAgain = false;

  /// Adding: how the new entry repeats (its day follows the picked day).
  RepeatChoice _repeat = RepeatChoice.none;

  /// Editing an entry of a repeat: that repeat (kept when stopped).
  Repeat? _repeatOf;

  /// The receipt photo as Save will leave it (feature 43): the entry's own,
  /// one picked here, or none. Removing or replacing takes effect on Save,
  /// like every other field.
  String? _photo;

  /// Its bytes, for the thumbnail and the viewer.
  Uint8List? _photoBytes;

  /// The photos picked in this sheet: kept already, but no entry names them
  /// until Save. Each one Save doesn't leave on the entry is discarded then,
  /// and all of them if the sheet closes without a Save.
  final _picked = <String>{};
  bool _saved = false;

  /// A pick that failed ("Couldn't add that photo"), or the camera refused
  /// on iPhone: said under the photo row until the next pick.
  ReceiptPick? _photoProblem;

  /// Add was pressed: missing fields now say so.
  bool _tried = false;
  bool _busy = false;

  /// The last Add, Save or Delete failed in the store.
  bool _failed = false;

  /// An edited save whose goal had money taken out: the least it can be
  /// (0: it can go entirely), and whether a change was refused for that.
  int _saveFloor = 0;
  bool _lockedOut = false;

  bool get _editing => widget.editing != null;

  /// "Wait a day instead" is offered: a new spend, not one answering a
  /// want ("Yes, add it"), and not a repeat (a repeat isn't a want).
  bool get _waitOffered =>
      !_editing &&
      widget.wantId == null &&
      _type == EntryType.spent &&
      _repeat == RepeatChoice.none;

  /// The want's name: the note, else the picked category's name.
  String? _waitName(AppLocalizations l10n) {
    final id = _category?.id ?? _custom;
    final byId = {for (final c in _customs) c.id: c};
    return waitNameFor(
      _note.text,
      id == null ? null : categoryName(l10n, id, byId),
    );
  }

  /// "Wait a day instead" can be used: a name, an amount that's empty or
  /// one Add takes, and an amount above 0 or a note.
  bool _waitReady(AppLocalizations l10n) {
    if (_busy || _currency == null || _home == null) return false;
    if (_waitName(l10n) == null) return false;
    final typed = _amount.text.trim().isNotEmpty;
    if (typed && _parsed?.problem != null) return false;
    return typed || _note.text.trim().isNotEmpty;
  }

  /// On the wait list for a day instead: the want is added (its amount only
  /// in the home currency, never converted), nothing goes in the journal,
  /// and the sheet closes; "On your wait list" shows with Undo.
  Future<void> _waitInstead() async {
    final l10n = AppLocalizations.of(context);
    final home = _home;
    final name = _waitName(l10n);
    if (!_waitReady(l10n) || home == null || name == null) return;
    final typed = _amount.text.trim().isNotEmpty;
    final minor = typed && _currency == home ? _parsed?.minor : null;
    setState(() {
      _busy = true;
      _failed = false;
    });
    final services = context.services;
    final Want want;
    try {
      want = await services.journal.addWant(
        name: name,
        amountMinor: minor,
        currency: home,
        waitDays: 1,
        today: services.localDay.todayWire,
      );
    } on Object catch (error, stack) {
      _storeFailed(error, stack);
      return;
    }
    if (mounted) Navigator.of(context).pop(_WaitedInstead(want));
  }

  String get _locale => context.readSession.device.localeName;

  @override
  void initState() {
    super.initState();
    _sheetsOpen.value++;
    final e = widget.editing;
    if (e != null) {
      _category = e.category;
      _custom = e.customCategory;
      _feeling = e.feeling;
      _note.text = e.note;
      _photo = e.photo;
    } else if (widget.prefill case final p?) {
      _note.text = p.note;
    }
    // The sheet as a photo pick left it (restoreDraft); the rest once the
    // journal is read (_load).
    final d = widget.draft;
    if (d != null) {
      _category = d.category;
      _custom = d.custom;
      _feeling = d.feeling;
      _note.text = d.note;
      _photo = d.photo;
      // Discarded on close unless Save keeps one, as any picked here.
      _picked.addAll(d.picked);
      _repeat = RepeatChoice.values.firstWhere((r) => r.id == d.repeat, orElse: () => RepeatChoice.none);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Your own categories are in the grid while Plus is on.
      (_services = context.services).plus?.addListener(_plusChanged);
      _load();
    });
  }

  void _plusChanged() {
    if (mounted) setState(() {});
  }

  bool get _hasCategory => _category != null || _custom != null;

  Future<(Set<SpendCategory>, List<CustomCategory>)> _readCategories() async {
    final store = context.services.journal;
    return (await store.hiddenBuiltIns(), await store.customCategories());
  }

  Future<void> _load() async {
    final services = context.services;
    final store = services.journal;
    final e = widget.editing;
    final home = await store.currency() ?? 'USD';
    // A new entry starts in the home currency (UX), or a prefill's when this
    // build lists it; an edit, in its own.
    final prefill = e == null ? widget.prefill : null;
    final currency =
        e?.currency ??
        (prefill != null && supportedCurrencies.contains(prefill.currency)
            ? prefill.currency
            : home);
    // A save shows where it goes: its own goal when it has one, else the
    // goal it was opened for (if active), else the default goal (where a
    // new save goes).
    final active = await store.activeGoals();
    final preset = widget.goalId;
    final goalId =
        e?.goalId ??
        (active.any((g) => g.id == preset)
            ? preset
            : (await store.activeGoal())?.id);
    final goal = goalId == null ? null : await store.goal(goalId);
    // The quick amounts (adding) come from what was spent before, and the
    // note's suggestions from what was noted.
    final entries = await store.entries();
    final floor = e == null ? 0 : await store.saveFloor(e);
    final repeatId = e?.repeatId;
    final repeat = repeatId == null ? null : await store.repeat(repeatId);
    final photoId = _photo;
    final photoBytes = photoId == null ? null : await store.readPhoto(photoId);
    if (!mounted) return;
    final (hidden, customs) = await _readCategories();
    if (!mounted) return;
    final today = services.localDay.today;
    setState(() {
      _hidden = hidden;
      _customs = customs;
      _home = home;
      _currency = currency;
      _goals = active;
      _goalId = goalId;
      _entries = entries;
      _goalName = goal?.name;
      _canAddAgain =
          e != null &&
          canAddAgain(
            e,
            goalId == null ? null : goal,
            plus: services.plus?.active ?? false,
          );
      _saveFloor = floor;
      _repeatOf = repeat;
      // Only if no other photo was picked meanwhile.
      if (_photo == photoId) _photoBytes = photoBytes;
      _today = today;
      _date = e?.date ?? today;
      if (prefill?.amountMinor case final minor? when currency == prefill?.currency) {
        _amount.text = inputAmount(minor, currency, _locale);
      }
      if (e != null) {
        _amount.text = inputAmount(e.amountMinor, currency, _locale);
        final rate = e.rate;
        if (rate != null) {
          _direction = rate.direction;
          _rate.text = rateInput(rate, _mark);
        }
      }
      // A draft's fields as typed: read again by Add and Save as any typing.
      final d = widget.draft;
      if (d != null) {
        _currency = d.currency ?? currency;
        if (d.goalId case final goal? when active.any((g) => g.id == goal)) _goalId = goal;
        _date = parseWireDate(d.date) ?? _date;
        _amount.text = d.amount;
        _rate.text = d.rate;
        _direction = d.direction;
      }
    });
    // The sheet has it now: a later pick keeps its own.
    if (widget.draft != null) unawaited(store.dropDraft());
  }

  /// A quick amount's tap: the amount field takes it (the caret at its end);
  /// nothing is saved until Add.
  void _useQuickAmount(int minor, String currency) {
    final text = inputAmount(minor, currency, _locale);
    setState(
      () => _amount.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );
  }

  /// A note suggestion's tap: the note takes it whole (the caret at its
  /// end); nothing is saved until Add or Save.
  void _useNote(String note) {
    setState(
      () => _note.value = TextEditingValue(
        text: note,
        selection: TextSelection.collapsed(offset: note.length),
      ),
    );
  }

  /// The sheet as it stands, kept while a photo pick is out: the amount and
  /// the rate as typed.
  EntryDraft _draftNow() {
    final date = _date;
    return EntryDraft(
      type: _type,
      editing: widget.editing?.id,
      amount: _amount.text,
      currency: _currency,
      rate: _rate.text,
      direction: _direction,
      category: _category,
      custom: _custom,
      feeling: _feeling,
      note: _note.text,
      date: date == null ? null : wireDate(date),
      goalId: _goalId,
      repeat: _repeat.id,
      photo: _photo,
      picked: {..._picked},
      wantId: widget.wantId,
    );
  }

  /// Take a photo or Choose from gallery (on an iPhone, from its library),
  /// or Cancel; then the app's copy, kept at once and shown; Save names it.
  Future<void> _pickPhoto() async {
    final picker = context.services.receiptPicker;
    if (picker == null || _busy) return;
    final l10n = AppLocalizations.of(context);
    // The keyboard closes first (the amount or the note may have the focus),
    // and the choices stand above whatever room it still takes while it
    // goes: never opened behind it.
    FocusManager.instance.primaryFocus?.unfocus();
    final source = await showModalBottomSheet<ReceiptSource>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TestId(
              'photo-take',
              button: true,
              child: FocusRing(builder: (_, focus) => ListTile(
                focusNode: focus,
                leading: const Icon(Icons.photo_camera_outlined),
                title: Text(l10n.entryPhotoTake),
                onTap: () => Navigator.of(context).pop(ReceiptSource.camera),
              )),
            ),
            TestId(
              'photo-choose',
              button: true,
              child: FocusRing(builder: (_, focus) => ListTile(
                focusNode: focus,
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(
                  entryPhotoChooseLabel(l10n, Theme.of(context).platform),
                ),
                onTap: () => Navigator.of(context).pop(ReceiptSource.gallery),
              )),
            ),
            TestId(
              'photo-cancel',
              button: true,
              child: FocusRing(builder: (_, focus) => ListTile(
                focusNode: focus,
                leading: const Icon(Icons.close),
                title: Text(l10n.cancel),
                onTap: () => Navigator.of(context).pop(),
              )),
            ),
          ],
        ),
      ),
      ),
    );
    if (source == null || !mounted) return;
    final store = context.services.journal;
    // Android may close the app while the camera's open: the sheet as it
    // stands, and the photo the camera takes, then come back at the next
    // start (restoreDraft). Gone as soon as the pick answers.
    try {
      await store.saveDraft(_draftNow());
    } on Object {
      // Picked without one.
    }
    final ReceiptPick pick;
    try {
      pick = await picker.pick(source);
    } finally {
      // Gone before anything else runs: a next pick's draft is never the
      // one deleted.
      await store.dropDraft();
    }
    if (!mounted) return;
    switch (pick) {
      case ReceiptPicked(:final jpeg):
        try {
          final id = await store.savePhoto(jpeg);
          if (!mounted) {
            unawaited(store.discardPhoto(id));
            return;
          }
          // Discarded on Save or close unless the entry keeps it.
          _picked.add(id);
          setState(() {
            _photo = id;
            _photoBytes = jpeg;
            _photoProblem = null;
          });
        } on Object {
          if (mounted) setState(() => _photoProblem = const ReceiptFailed());
        }
      case ReceiptCancelled():
        break;
      case ReceiptCameraDenied() || ReceiptFailed():
        setState(() => _photoProblem = pick);
    }
  }

  /// The photo row's buttons: full width, at least 48 dp tall and taller as
  /// their words wrap (never cut off), the text from the start.
  static final _photoButtonStyle = OutlinedButton.styleFrom(
    minimumSize: const Size.fromHeight(48),
    alignment: AlignmentDirectional.centerStart,
    padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 10),
  );

  /// The photo row: Add a receipt photo, or the thumbnail with Replace and
  /// Remove. Nothing when the phone has no picker (most tests).
  Widget _photoRow(AppLocalizations l10n, ThemeData theme) {
    if (context.services.receiptPicker == null) return const SizedBox.shrink();
    final bytes = _photoBytes;
    final problem = switch (_photoProblem) {
      ReceiptCameraDenied() => l10n.entryPhotoCameraDenied,
      ReceiptFailed() => l10n.entryPhotoError,
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_photo == null || bytes == null)
          TestId(
            'add-photo',
            button: true,
            // Full width, its words wrapping whole: never cut off.
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: _photoButtonStyle,
                icon: const Icon(Icons.receipt_long_outlined, size: 18),
                label: Text(l10n.entryPhotoAdd),
                onPressed: _pickPhoto,
              ),
            ),
          )
        else ...[
          TestId(
            'photo-thumb',
            button: true,
            child: Semantics(
              label: l10n.entryPhotoThumb,
              button: true,
              excludeSemantics: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => showReceiptPhoto(context, bytes),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(bytes, width: 96, height: 96, fit: BoxFit.cover, gaplessPlayback: true),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          // Each on its own full-width line, its words wrapping whole.
          TestId(
            'photo-replace',
            button: true,
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton(style: _photoButtonStyle, onPressed: _pickPhoto, child: Text(l10n.entryPhotoReplace)),
            ),
          ),
          const SizedBox(height: 8),
          TestId(
            'photo-remove',
            button: true,
            child: SizedBox(
              width: double.infinity,
              // On Save, like every other field; Cancel brings it back.
              child: OutlinedButton(
                style: _photoButtonStyle,
                onPressed: () => setState(() {
                  _photo = null;
                  _photoBytes = null;
                }),
                child: Text(l10n.entryPhotoRemove),
              ),
            ),
          ),
        ],
        if (problem != null) ...[
          const SizedBox(height: 4),
          Text(problem, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
        ],
      ],
    );
  }

  @override
  void dispose() {
    _sheetsOpen.value--;
    _services?.plus?.removeListener(_plusChanged);
    if (!_saved) {
      for (final id in _picked) {
        unawaited(_services?.journal.discardPhoto(id));
      }
    }
    _amount.dispose();
    _note.dispose();
    _rate.dispose();
    super.dispose();
  }

  /// The phone's decimal separator: the only mark a rate is typed with (UX).
  String get _mark => rateMark(_locale);

  /// The entry is in another currency than the journal's.
  bool get _abroad {
    final currency = _currency;
    final home = _home;
    return currency != null && home != null && currency != home;
  }

  /// The typed rate, read; null in the home currency.
  ParsedRate? get _parsedRate =>
      _abroad ? parseRate(_rate.text, _direction, mark: _mark) : null;

  /// The amount in the home currency, once the amount and the rate are both
  /// read; null until then, and in the home currency.
  Conversion? get _conversion {
    final minor = _parsed?.minor;
    final rate = _parsedRate?.rate;
    if (minor == null || rate == null) return null;
    return convertToHome(
      amountMinor: minor,
      currency: _currency!,
      home: _home!,
      rate: rate,
    );
  }

  /// The rate's error line: after Add for an empty or zero rate; at once for
  /// one that can't be read, and for an amount that comes out too small or
  /// too large in the home currency.
  String? _rateError(AppLocalizations l10n) {
    final problem = _parsedRate?.problem;
    if (problem != null) {
      return switch (problem) {
        RateProblem.invalid => l10n.rateFormatError(_mark, '36${_mark}5'),
        RateProblem.empty => _tried ? l10n.rateEmpty : null,
        RateProblem.zero => _tried ? l10n.rateZero : null,
      };
    }
    return switch (_conversion?.problem) {
      null => null,
      ConversionProblem.tooLarge => l10n.addAmountTooBig,
      ConversionProblem.tooSmall => l10n.rateTooSmall(
        formatMoney(1, _home!, _locale),
      ),
    };
  }

  /// The currency chip: the picker, then, in another currency, the last rate
  /// typed for it (if any).
  Future<void> _pickCurrency() async {
    final current = _currency;
    final home = _home;
    if (current == null || home == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => CurrencyPickerScreen(current: current)),
    );
    if (picked == null || picked == current || !mounted) return;
    final last = picked == home
        ? null
        : await context.services.journal.lastRate(picked);
    if (!mounted) return;
    setState(() {
      _currency = picked;
      _rateTyped.clear();
      _direction = last?.direction ?? RateDirection.toHome;
      _rate.text = last == null ? '' : rateInput(last, _mark);
    });
  }

  /// ⇄: the rate typed the other way ("1 THB = 0.0256 EUR"). What was typed
  /// each way is kept, so flipping back loses nothing.
  void _flip() {
    setState(() {
      _rateTyped[_direction] = _rate.text;
      _direction = _direction == RateDirection.toHome
          ? RateDirection.fromHome
          : RateDirection.toHome;
      _rate.text = _rateTyped[_direction] ?? '';
    });
  }

  ParsedAmount? get _parsed {
    final currency = _currency;
    return currency == null ? null : parseAmount(_amount.text, currency);
  }

  /// The amount's error line: after Add for an empty or zero amount; at once
  /// for a pasted amount that can't be read, or one that's too large, or for
  /// a save lowered below what was taken out of its goal.
  String? _amountError(AppLocalizations l10n) {
    final parsed = _parsed;
    final minor = parsed?.minor;
    // The floor is a home amount: in another currency, the amount converted
    // (none until the rate is read).
    final atHome = _abroad ? _conversion?.minor : minor;
    if (_saveFloor > 0 &&
        _type == EntryType.saved &&
        atHome != null &&
        atHome < _saveFloor) {
      return l10n.saveLockedByTakeOut(_goalName ?? '');
    }
    final problem = parsed?.problem;
    return switch (problem) {
      null => null,
      AmountProblem.tooBig => l10n.addAmountTooBig,
      AmountProblem.invalid => l10n.addAmountError,
      AmountProblem.empty ||
      AmountProblem.zero => _tried ? l10n.addAmountError : null,
    };
  }

  Future<void> _submit() async {
    final currency = _currency;
    final date = _date;
    final parsed = _parsed;
    if (_busy || currency == null || date == null || parsed == null) return;
    final spend = _type == EntryType.spent;
    final l10n = AppLocalizations.of(context);
    // In another currency, a rate that converts the amount (feature 19).
    final abroad = _abroad;
    final rate = _parsedRate?.rate;
    final converted = _conversion?.minor;
    if (parsed.problem != null ||
        (spend && !_hasCategory) ||
        _amountError(l10n) != null ||
        (abroad && converted == null)) {
      setState(() => _tried = true);
      return;
    }
    // A save its goal needs can't become a spend (money was taken out).
    if (_saveFloor > 0 && spend) {
      setState(() {
        _failed = true;
        _lockedOut = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _failed = false;
      _lockedOut = false;
    });
    final services = context.services;
    final store = services.journal;
    final editing = widget.editing;
    final Map<String, Goal> goalsBefore;
    final Entry saved;
    try {
      // The goals' stamps before the save: a band or a goal it fills in
      // shows as a new stamp after it (feature 34).
      goalsBefore = {for (final g in await store.goals()) g.id: g};
      if (editing == null) {
        // A repeat stays in the home currency for now: in another currency,
        // Add makes none. A category of your own repeats too (L38).
        final repeat = abroad ? null : scheduleFor(_repeat, date);
        saved = await store.addEntry(
          type: _type,
          amountMinor: parsed.minor!,
          currency: currency,
          localDate: wireDate(date),
          category: _category,
          customCategory: _custom,
          feeling: _feeling,
          note: _note.text,
          goalId: spend ? null : _goalId,
          // The first of a repeat: it adds the next ones on their days.
          repeat: repeat,
          today: repeat == null ? null : services.localDay.todayWire,
          rate: abroad ? rate : null,
          photo: _photo,
        );
        // The pig answers what was just added (plan §4.4).
        final reaction = !spend
            ? PigReaction.save
            : switch (_feeling) {
                Feeling.worthIt => PigReaction.worth,
                Feeling.notSure => PigReaction.notSure,
                Feeling.notReally => PigReaction.notReally,
                null => PigReaction.spend,
              };
        // First, while lastAdd is still the last Add's: Home works out the
        // face it showed just before this one (feature 7).
        services.justAdded.value = JustAdded(
          entryId: saved.id,
          reaction: reaction,
        );
        // A new Add's reaction takes over from a milestone shown this visit
        // (feature 31); one this Add reaches shows once the sheet has closed.
        services.lastMilestone.value = null;
        services.lastChallengeDone.value = null;
        services.lastAdd.value = reaction;
      } else {
        saved = await store.updateEntry(
          editing.copyWith(
            type: _type,
            amountMinor: parsed.minor!,
            category: _category,
            customCategory: _custom,
            clearCategory: !_hasCategory,
            feeling: _feeling,
            clearFeeling: _feeling == null,
            note: _note.text,
            localDate: wireDate(date),
            // The goal chosen (several goals), else the one it has.
            goalId: spend ? null : _goalId,
            // Its currency may change; the store converts it again (or, back
            // in the home currency, keeps no rate).
            currency: currency,
            rate: abroad ? rate : null,
            convertedMinor: abroad ? converted : null,
            clearRate: !abroad,
            // The store deletes the photo it replaces or removes.
            photo: _photo,
            clearPhoto: _photo == null,
          ),
        );
      }
    } on Object catch (error, stack) {
      _storeFailed(error, stack);
      return;
    }
    // The photos picked here that the entry doesn't keep go now.
    _saved = true;
    for (final id in _picked) {
      if (id != saved.photo) unawaited(store.discardPhoto(id));
    }
    // Felt once the store has it: light, or medium for a band or a goal.
    unawaited(feelSaved(store, saved, goalsBefore: goalsBefore));
    // An add hands back what it added: "Added" (and, after a spend, the
    // round-up offer) shows once the sheet is down.
    if (mounted) {
      Navigator.of(context).pop(editing == null ? _Added(saved) : true);
    }
  }

  /// The store refused or failed: the sheet stays usable and says so once,
  /// and the error is reported (crash reports scrub it).
  void _storeFailed(Object error, StackTrace stack) {
    // Refused because money was taken out of the goal: said, not reported.
    final locked = error is LockedByTakeOut;
    if (!locked) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'entry sheet',
        ),
      );
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _failed = true;
      _lockedOut = locked;
    });
  }

  /// Delete, at once: nothing is asked, as "Deleted." offers Undo on the
  /// screen the sheet was opened from (showEntrySheet).
  Future<void> _delete() async {
    // A save its goal needs can't go (money was taken out): said at once.
    if (_saveFloor > 0) {
      setState(() {
        _failed = true;
        _lockedOut = true;
      });
      return;
    }
    final id = widget.editing!.id;
    // An entry of a running repeat: deleting it doesn't stop the repeat, and
    // "Deleted." says so.
    final stillRepeats = _repeatOf?.running ?? false;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await context.services.journal.deleteEntry(id);
    } on Object catch (error, stack) {
      _storeFailed(error, stack);
      return;
    }
    if (mounted) {
      Navigator.of(context).pop(EntryDeleted(id, stillRepeats: stillRepeats));
    }
  }

  Future<void> _pickDate() async {
    final today = _today;
    final date = _date;
    if (today == null || date == null) return;
    // Drop the amount's focus first: when the picker closes, the keyboard
    // doesn't come back and the sheet doesn't jump up to the amount.
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2000),
      // No future days.
      lastDate: today,
    );
    if (picked == null || !mounted) return;
    final day = dateOnly(picked);
    setState(() {
      _date = day;
      // The repeat's day follows the picked day; "the last day" only while
      // the picked day is its month's last.
      if (!repeatChoicesFor(day).contains(_repeat)) {
        _repeat = RepeatChoice.monthly;
      }
    });
  }

  /// Adding: how the entry repeats, from the choices for its day.
  Future<void> _pickRepeat() async {
    final date = _date;
    if (date == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await showRepeatChoices(
      context,
      date: date,
      dateLocale: context.readSession.dateLocale,
      current: _repeat,
    );
    if (picked != null && mounted) setState(() => _repeat = picked);
  }

  /// "Manage": the sheet closes, and the repeat's page opens in Me.
  void _manageRepeat(Repeat repeat) {
    final router = GoRouter.of(context);
    Navigator.of(context).pop(false);
    router.go(MeRoutes.repeat(repeat.id));
  }

  /// Add category (Plus): the paywall first without it, then the editor
  /// over the sheet; the new category comes back picked.
  Future<void> _addCategory() async {
    // As for the date: the keyboard doesn't come back to the amount.
    FocusManager.instance.primaryFocus?.unfocus();
    if (!await requirePlus(context) || !mounted) return;
    final id = await context.push<String>(CategoryRoutes.create);
    if (!mounted) return;
    final (hidden, customs) = await _readCategories();
    if (!mounted) return;
    setState(() {
      _hidden = hidden;
      _customs = customs;
      if (id != null) {
        _category = null;
        _custom = id;
      }
    });
  }

  /// The grid: the categories offered (the spend's own and the one picked
  /// always among them), then Add category in builds with Plus.
  List<_Tile> _tiles(AppLocalizations l10n) {
    final plus = context.services.plus;
    final picked = _category?.id ?? _custom;
    final byId = {for (final c in _customs) c.id: c};
    final number = {for (final (i, c) in _customs.indexed) c.id: i + 1};
    void pick(String id) => setState(() {
      _category = SpendCategory.fromId(id);
      _custom = _category == null ? id : null;
    });
    return [
      for (final id in offeredCategories(
        hidden: _hidden,
        customs: _customs,
        plus: plus?.active ?? false,
        keep: [?widget.editing?.categoryId, ?picked],
      ))
        _Tile(
          id: number.containsKey(id)
              ? 'add-cat-custom-${number[id]}'
              : 'add-cat-$id',
          label: categoryName(l10n, id, byId),
          icon: categoryIcon(id, byId),
          selected: id == picked,
          onTap: () => pick(id),
        ),
      if (plus != null)
        _Tile(
          id: 'add-cat-add',
          label: l10n.categoryAdd,
          icon: Icons.add,
          onTap: _addCategory,
        ),
    ];
  }

  String _dateLabel(AppLocalizations l10n, DateTime date, DateTime today) {
    if (date == today) return l10n.addDateToday;
    if (date == DateTime(today.year, today.month, today.day - 1)) {
      return l10n.addDateYesterday;
    }
    return DateFormat.yMMMd(context.readSession.dateLocale).format(date);
  }

  String _symbol(String currency) {
    try {
      return NumberFormat.simpleCurrency(
        locale: _locale,
        name: currency,
      ).currencySymbol;
    } on Object {
      return currency;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final currency = _currency;
    final date = _date;
    final today = _today;
    final spend = _type == EntryType.spent;
    final parsed = _parsed;
    final amountError = _amountError(l10n);
    final home = _home;
    final abroad = _abroad;
    final rateError = _rateError(l10n);
    final converted = _conversion?.minor;
    // The rate as typed: "1 EUR = [39.12] THB", or the other way round.
    final (rateFrom, rateTo) = switch ((currency, home)) {
      (final c?, final h?) =>
        _direction == RateDirection.toHome ? (c, h) : (h, c),
      _ => ('', ''),
    };
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Material(
      color: theme.colorScheme.surface,
      // Above the keyboard: the form scrolls, and Add stays in reach.
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          children: [
            Padding(
              // Room under the title: at large text it can take two lines
              // ("Neuer Eintrag"), and its last line mustn't touch the
              // form scrolling under it.
              padding: const EdgeInsets.fromLTRB(4, 4, 16, 8),
              child: Row(
                children: [
                  TestId(
                    'add-back',
                    button: true,
                    child: IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: l10n.cancel,
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  ),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: WholeWordsText(
                        _editing ? l10n.editSheetLabel : l10n.addSheetLabel,
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                  ),
                  // The entry's menu (as the goal's): Add again today, also
                  // offered by a long-press on its Timeline row.
                  if (_editing && _canAddAgain)
                    TestId(
                      'edit-more',
                      button: true,
                      child: PopupMenuButton<String>(
                        enabled: !_busy,
                        onSelected: (_) =>
                            Navigator.of(context).pop(const _AddAgain()),
                        itemBuilder: (_) => [
                          appMenuItem(
                            value: 'again',
                            child: TestId(
                              'edit-repeat',
                              child: Text(l10n.entryRepeat),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              // A keyboard's focus comes fully into view, ring and all,
              // never cut where the list meets the pinned bar below.
              child: RevealFocused(
              child: currency == null || date == null || today == null
                  ? const SizedBox.shrink()
                  // Its own focus group (F-166-1): Tab goes through every
                  // control of the form, in reading order, before the bar's
                  // Add below it. Ordered with the bar, the controls scrolled
                  // below the fold came after Add (with the keyboard up,
                  // little of the form is in view), and Tab skipped them.
                  : FocusTraversalGroup(
                  child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      children: [
                        // A pill while its labels fit at 0.75 or more, both
                        // at one size, else chips at full size (decision 121).
                        AdaptiveChoice<EntryType>(
                          choices: [
                            ('add-seg-spent', l10n.addSegSpent, EntryType.spent),
                            ('add-seg-saved', l10n.addSegSaved, EntryType.saved),
                          ],
                          selected: _type,
                          onSelected: (t) => setState(() => _type = t),
                          labelRoom: (context, width) =>
                              segmentedButtonLabelRoom(context, width, 2),
                          pill: (context) => SegmentedButton<EntryType>(
                            showSelectedIcon: false,
                            segments: [
                              for (final (t, id, label) in [
                                (
                                  EntryType.spent,
                                  'add-seg-spent',
                                  l10n.addSegSpent,
                                ),
                                (
                                  EntryType.saved,
                                  'add-seg-saved',
                                  l10n.addSegSaved,
                                ),
                              ])
                                ButtonSegment(
                                  value: t,
                                  label: TestId(
                                    id,
                                    button: true,
                                    selected: _type == t,
                                    // One word: whole, smaller only if it
                                    // must, and both at one size.
                                    child: SegmentLabel(
                                      label,
                                      all: [l10n.addSegSpent, l10n.addSegSaved],
                                    ),
                                  ),
                                ),
                            ],
                            selected: {_type},
                            onSelectionChanged: (s) =>
                                setState(() => _type = s.first),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TestId(
                          'add-amount',
                          child: TextField(
                            // Asks the keyboard not to learn from what is typed here (Android).
                            enableIMEPersonalizedLearning: false,
                            controller: _amount,
                            autofocus: !_editing,
                            keyboardType: TextInputType.numberWithOptions(
                              decimal: minorDigitsOf(currency) > 0,
                            ),
                            inputFormatters: [
                              AmountInputFormatter(minorDigitsOf(currency)),
                            ],
                            onChanged: (_) => setState(() {}),
                            // Typed text in ink, larger for the amount.
                            style: context.inputText?.copyWith(fontSize: 24),
                            decoration: InputDecoration(
                              labelText: l10n.addAmountLabel,
                              prefixText: '${_symbol(currency)} ',
                              errorText: amountError,
                              // The take-out lock names the goal: up to 40
                              // characters, at text ×2.
                              errorMaxLines: 8,
                            ),
                          ),
                        ),
                        // How the amount was read, whenever it can be; not
                        // in another currency, where it would only repeat the
                        // field (the amount at home follows the rate).
                        if (!abroad &&
                            amountError == null &&
                            parsed?.minor != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4, left: 12),
                            child: TestId(
                              'add-amount-preview',
                              // One line, whole: smaller only if the largest
                              // amount can't fit at 320 dp and 200 % text.
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  l10n.addAmountPreview(
                                    formatMoney(
                                      parsed!.minor!,
                                      currency,
                                      _locale,
                                    ),
                                  ),
                                  maxLines: 1,
                                  softWrap: false,
                                  style: muted,
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 8),
                        // The entry's currency: the home one unless another
                        // is picked (feature 19).
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TestId(
                            'add-currency',
                            button: true,
                            child: ActionChip(
                              avatar: const Icon(
                                Icons.currency_exchange,
                                size: 18,
                              ),
                              label: Semantics(
                                label: l10n.addCurrency(
                                  l10n.currencyName(currency),
                                ),
                                child: ExcludeSemantics(child: Text(currency)),
                              ),
                              onPressed: _busy ? null : _pickCurrency,
                            ),
                          ),
                        ),
                        if (abroad) ...[
                          const SizedBox(height: 16),
                          Text(
                            l10n.rateLabel,
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: TestId(
                                  'add-rate',
                                  child: TextField(
                                    // Asks the keyboard not to learn from what is
                                    // typed here (Android).
                                    enableIMEPersonalizedLearning: false,
                                    controller: _rate,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    inputFormatters: [_RateFormatter(_mark)],
                                    onChanged: (_) => setState(() {}),
                                    style: context.inputText,
                                    decoration: InputDecoration(
                                      // "1 EUR =", over what's typed.
                                      labelText: l10n.rateOne(rateFrom),
                                      // "THB", always shown after it.
                                      suffixIcon: Padding(
                                        padding: const EdgeInsetsDirectional
                                            .only(start: 8, end: 12),
                                        child: Text(
                                          rateTo,
                                          style: context.inputText,
                                        ),
                                      ),
                                      suffixIconConstraints:
                                          const BoxConstraints(minHeight: 48),
                                      errorText: rateError,
                                      errorMaxLines: 4,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              TestId(
                                'add-rate-flip',
                                button: true,
                                child: IconButton(
                                  icon: const Icon(Icons.swap_horiz),
                                  tooltip: l10n.rateFlip,
                                  onPressed: _flip,
                                ),
                              ),
                            ],
                          ),
                        ],
                        // In another currency: the amount at home, as it
                        // will be counted, once the rate is read. A sentence
                        // (UX), so it can't be read as a second sum; it
                        // wraps at large text. Under the rate it comes from
                        // (UX).
                        if (abroad && amountError == null && converted != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4, left: 12),
                            child: TestId(
                              'add-converted',
                              child: Text(
                                l10n.travelHomeAmount(
                                  formatMoney(converted, home!, _locale),
                                ),
                                style: muted,
                              ),
                            ),
                          ),
                        // By the picked category's id: a built-in or your
                        // own (#49). After the money being typed: its
                        // currency, rate and amount at home (UX).
                        if (spend && !_editing && _hasCategory)
                          _QuickAmounts(
                            amounts: quickAmounts(
                              _entries,
                              categoryId: (_category?.id ?? _custom)!,
                              currency: currency,
                            ),
                            currency: currency,
                            locale: _locale,
                            onUse: (minor) => _useQuickAmount(minor, currency),
                          ),
                        const SizedBox(height: 16),
                        if (spend) ...[
                          Text(
                            l10n.addCategoryLabel,
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 8),
                          _CategoryGrid(tiles: _tiles(l10n)),
                          if (_tried && !_hasCategory)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  l10n.addCategoryError,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.error,
                                  ),
                                ),
                              ),
                            ),
                        ] else if (_goalChoice) ...[
                          // Several goals (Plus): which one this save is for,
                          // one always picked, oldest goal first.
                          Text(
                            l10n.addSaveToward,
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 8),
                          ChipWrap(
                            chips: (rowWidth) => [
                              for (final (i, g) in _goals.indexed)
                                TestId(
                                  'add-goal-${i + 1}',
                                  button: true,
                                  selected: _goalId == g.id,
                                  child: ChoiceChip(
                                    label: ChipLabel(g.name, rowWidth: rowWidth),
                                    selected: _goalId == g.id,
                                    showCheckmark: false,
                                    onSelected: (_) => setState(() {
                                      _goalId = g.id;
                                      _goalName = g.name;
                                    }),
                                  ),
                                ),
                            ],
                          ),
                        ] else
                          Text(
                            _goalName == null
                                ? l10n.addNoGoal
                                : l10n.addGoesTo(_goalName!),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        const SizedBox(height: 16),
                        TestId(
                          'add-note',
                          child: TextField(
                            // Asks the keyboard not to learn from what is typed here (Android).
                            enableIMEPersonalizedLearning: false,
                            controller: _note,
                            maxLength: maxNoteLength,
                            // Up to 3 lines, so a long note is seen whole;
                            // still one line of text: Enter is Done, and a
                            // pasted line break becomes a space.
                            minLines: 1,
                            maxLines: 3,
                            keyboardType: TextInputType.text,
                            textInputAction: TextInputAction.done,
                            inputFormatters: const [LineBreaksAsSpaces()],
                            textCapitalization: TextCapitalization.sentences,
                            onChanged: (_) => setState(() => _noteTyped = true),
                            style: context.inputText,
                            decoration: InputDecoration(
                              labelText: l10n.addNoteLabel,
                              hintText: spend
                                  ? l10n.addNoteHintSpent
                                  : l10n.addNoteHintSaved,
                              hintMaxLines: 2,
                              errorMaxLines: 3,
                            ),
                          ),
                        ),
                        // Feature 29: past notes that start the same way,
                        // this spend's category (or saves) first. On the
                        // phone only.
                        if (_noteTyped)
                          _NoteSuggestions(
                            notes: noteSuggestions(
                              _entries,
                              typed: _note.text,
                              type: _type,
                              categoryId: spend ? (_category?.id ?? _custom) : null,
                              editing: widget.editing?.id,
                            ),
                            onUse: _useNote,
                          ),
                        if (spend) ...[
                          const SizedBox(height: 8),
                          Text(
                            l10n.addFeelingLabel,
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 8),
                          ChipWrap(
                            chips: (rowWidth) => [
                              for (final (f, id, label) in [
                                (
                                  Feeling.worthIt,
                                  'add-feel-worth',
                                  l10n.feelWorth,
                                ),
                                (
                                  Feeling.notSure,
                                  'add-feel-not-sure',
                                  l10n.feelNotSure,
                                ),
                                (
                                  Feeling.notReally,
                                  'add-feel-not-really',
                                  l10n.feelNotReally,
                                ),
                              ])
                                TestId(
                                  id,
                                  button: true,
                                  selected: _feeling == f,
                                  child: ChoiceChip(
                                    label: ChipLabel(label, rowWidth: rowWidth),
                                    selected: _feeling == f,
                                    showCheckmark: false,
                                    // Tap again to clear: "Worth it?" is optional.
                                    onSelected: (_) => setState(
                                      () => _feeling = _feeling == f ? null : f,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 16),
                        ChipWrap(
                          chips: (rowWidth) => [
                            TestId(
                              'add-date',
                              button: true,
                              child: ActionChip(
                                avatar: const Icon(
                                  Icons.calendar_today,
                                  size: 18,
                                ),
                                // Less the calendar icon and its gap.
                                label: ChipLabel(
                                  _dateLabel(l10n, date, today),
                                  rowWidth: rowWidth - 26,
                                ),
                                onPressed: _pickDate,
                              ),
                            ),
                          ],
                        ),
                        // Feature 43: one receipt photo, on the phone only.
                        if (context.services.receiptPicker != null) ...[
                          const SizedBox(height: 8),
                          _photoRow(l10n, theme),
                        ],
                        // Adding only: whether it repeats, worded from the
                        // picked day.
                        if (!_editing) ...[
                          const SizedBox(height: 8),
                          _RepeatRow(
                            choice: _repeat,
                            date: date,
                            onTap: _pickRepeat,
                            off: abroad ? l10n.repeatHomeCurrencyOnly : null,
                          ),
                        ],
                        // A new spend's quieter way out, the form's last
                        // row: on the wait list for a day instead. Off
                        // (heard as unavailable, no tap) until there's a
                        // name and an amount or a note.
                        if (_waitOffered) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TestId(
                              'add-wait-instead',
                              button: true,
                              // At the start like the form's other rows,
                              // every line when it wraps.
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  alignment: AlignmentDirectional.centerStart,
                                ),
                                onPressed:
                                    _waitReady(l10n) ? _waitInstead : null,
                                child: WholeWordsText(
                                  l10n.addWaitInstead,
                                  textAlign: TextAlign.start,
                                ),
                              ),
                            ),
                          ),
                        ],
                        // Editing an entry of a repeat: which one, and
                        // where to change it.
                        if (_editing && _repeatOf != null)
                          _RepeatInfo(
                            entry: widget.editing!,
                            repeat: _repeatOf!,
                            onManage: () => _manageRepeat(_repeatOf!),
                          ),
                      ],
                    ),
                  ),
              ),
            ),
            if (_failed)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _lockedOut
                        ? l10n.saveLockedByTakeOut(_goalName ?? '')
                        : l10n.errGeneric,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                // Side by side when they fit; when they don't (large text),
                // they stack, Save on top: whole words always.
                child: _editing
                    ? OverflowBar(
                        alignment: MainAxisAlignment.spaceBetween,
                        overflowAlignment: OverflowBarAlignment.end,
                        overflowDirection: VerticalDirection.up,
                        spacing: 8,
                        overflowSpacing: 8,
                        children: [
                          TestId(
                            'edit-delete',
                            button: true,
                            child: TextButton(
                              onPressed: _busy ? null : _delete,
                              child: ButtonLabel(l10n.editDelete),
                            ),
                          ),
                          TestId(
                            'edit-save',
                            button: true,
                            child: FilledButton(
                              onPressed: _busy ? null : _submit,
                              child: ButtonLabel(l10n.editSave),
                            ),
                          ),
                        ],
                      )
                    : SizedBox(
                        width: double.infinity,
                        child: TestId(
                          'add-submit',
                          button: true,
                          child: FilledButton(
                            onPressed: _busy ? null : _submit,
                            child: ButtonLabel(l10n.addSubmit),
                          ),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Feature 3: the last different amounts spent in the picked category,
/// newest first, as chips; a tap uses one ("Use $12.50").
class _QuickAmounts extends StatelessWidget {
  const _QuickAmounts({
    required this.amounts,
    required this.currency,
    required this.locale,
    required this.onUse,
  });

  final List<int> amounts;
  final String currency;
  final String locale;
  final ValueChanged<int> onUse;

  @override
  Widget build(BuildContext context) {
    if (amounts.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (i, minor) in amounts.indexed)
            TestId(
              'add-quick-$i',
              button: true,
              child: ActionChip(
                label: Builder(
                  builder: (context) {
                    final text = formatMoney(minor, currency, locale);
                    return Semantics(
                      label: l10n.quickAmountUse(text),
                      excludeSemantics: true,
                      child: Text(text),
                    );
                  },
                ),
                onPressed: () => onUse(minor),
              ),
            ),
        ],
      ),
    );
  }
}

/// Feature 29: past notes that start the way the note does, as chips under
/// it, like the quick amounts; a tap fills the note ("Use the note Coffee").
/// A long note wraps inside its chip, in whole words, rather than fading
/// out at its edge. When they show or change, they're scrolled into view:
/// with the keyboard up the form is short, and the note is often at its
/// foot, so chips under it would be out of sight (and out of reach of a
/// screen reader's swipe).
class _NoteSuggestions extends StatefulWidget {
  const _NoteSuggestions({required this.notes, required this.onUse});

  final List<String> notes;
  final ValueChanged<String> onUse;

  @override
  State<_NoteSuggestions> createState() => _NoteSuggestionsState();
}

class _NoteSuggestionsState extends State<_NoteSuggestions> {
  List<String> get notes => widget.notes;
  ValueChanged<String> get onUse => widget.onUse;

  @override
  void initState() {
    super.initState();
    _bringIntoView();
  }

  @override
  void didUpdateWidget(_NoteSuggestions old) {
    super.didUpdateWidget(old);
    if (!listEquals(old.notes, notes)) _bringIntoView();
  }

  /// After this frame's layout: only as far as needed to show the chips'
  /// last row at the foot of the form, so the note stays in view above.
  void _bringIntoView() {
    if (notes.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || notes.isEmpty) return;
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
    });
  }

  /// A chip's padding and its label's, at their widest (normal text size):
  /// how much narrower than the row a label is.
  static const _chipInsets = 32.0;

  @override
  Widget build(BuildContext context) {
    if (notes.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: LayoutBuilder(
        builder: (context, box) {
          // The label's width set here, so the chip measures it at the width
          // it draws it at (it wraps, rather than losing its last line).
          final width = box.maxWidth > _chipInsets
              ? box.maxWidth - _chipInsets
              : 0.0;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, note) in notes.indexed)
                TestId(
                  'add-note-suggestion-$i',
                  button: true,
                  child: ActionChip(
                    label: Semantics(
                      label: l10n.noteSuggestionUse(note),
                      excludeSemantics: true,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: width),
                        // Whole: a note has fewer lines than characters.
                        child: Text(
                          note,
                          softWrap: true,
                          maxLines: maxNoteLength,
                        ),
                      ),
                    ),
                    onPressed: () => onUse(note),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// One cell of the category grid: a category, or Add category ([selected]
/// null: an action, never picked).
class _Tile {
  const _Tile({
    required this.id,
    required this.label,
    required this.icon,
    this.selected,
    required this.onTap,
  });

  final String id;
  final String label;
  final IconData icon;
  final bool? selected;
  final VoidCallback onTap;
}

/// The tiles, as many to a row as their words allow whole at the person's
/// text size (categoryGridColumns: 3, 2 or 1; a short last row keeps the
/// same cell width); each row as tall as its tallest label (large text
/// wraps, never cuts, and is never made smaller).
class _CategoryGrid extends StatelessWidget {
  const _CategoryGrid({required this.tiles});

  final List<_Tile> tiles;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    return LayoutBuilder(
      builder: (context, box) {
        final columns = categoryGridColumns(
          context,
          labels: [for (final t in tiles) t.label],
          style: theme.textTheme.bodySmall,
          width: box.maxWidth,
        );
        Widget cell(_Tile t) {
          final on = t.selected ?? false;
          return TestId(
            t.id,
            button: true,
            selected: t.selected,
            // The ring flush with the tile's own corners (F3).
            child: FocusRing(
              radius: 12,
              insets: EdgeInsets.zero,
              builder: (_, focus) => Material(
              color: on
                  ? context.palette.pillBackground
                  : theme.colorScheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: on ? accent : theme.colorScheme.outlineVariant,
                  width: on ? 2 : 1,
                ),
              ),
              child: InkWell(
                focusNode: focus,
                borderRadius: BorderRadius.circular(12),
                onTap: t.onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 72),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(t.icon, color: on ? accent : null),
                        const SizedBox(height: 4),
                        Text(
                          t.label,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            ),
          );
        }

        return Column(
          children: [
            for (var row = 0; row < tiles.length; row += columns)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < columns; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: row + i < tiles.length
                              ? cell(tiles[row + i])
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The Add sheet's Repeat row: "Doesn't repeat", or the schedule the picked
/// day makes, with the shorter-months hint for days 29 and 30. With [off],
/// why this entry can't repeat: the row says so in the hint's place,
/// "Doesn't repeat" over it, and can't be tapped (the choice made is kept
/// for when it can again).
class _RepeatRow extends StatelessWidget {
  const _RepeatRow({
    required this.choice,
    required this.date,
    required this.onTap,
    this.off,
  });

  final RepeatChoice choice;
  final DateTime date;
  final VoidCallback onTap;
  final String? off;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final off = this.off;
    final schedule = off == null ? scheduleFor(choice, date) : null;
    final value = schedule == null
        ? l10n.repeatNone
        : scheduleText(l10n, context.session.dateLocale, schedule);
    final hint = off ?? scheduleHint(l10n, schedule);
    final tile = FocusRing(builder: (_, focus) => ListTile(
        focusNode: focus,
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.repeat),
        title: Text(l10n.addRepeat),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value),
            if (hint != null)
              Text(
                hint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
        trailing: off == null ? const Icon(Icons.chevron_right) : null,
        onTap: off == null ? onTap : null,
      ));
    return TestId(
      'add-repeat',
      button: off == null,
      // Off, a screen reader hears the row as unavailable, and why. The
      // tile keeps its look (a greyed row would dim the reason too), so its
      // own node, which says enabled, is left out of the merge. One tree
      // either way, so switching currency keeps the row's focus.
      child: Semantics(
        enabled: off == null ? null : false,
        label: off == null ? null : [l10n.addRepeat, value, off].join('\n'),
        child: ExcludeSemantics(excluding: off != null, child: tile),
      ),
    );
  }
}

/// Editing an entry of a repeat: "Added by your repeat: Every month on day
/// 1" (or that the repeat is stopped), with Manage while it runs. The
/// repeat's first entry, the person's own, shows just its schedule.
class _RepeatInfo extends StatelessWidget {
  const _RepeatInfo({
    required this.entry,
    required this.repeat,
    required this.onManage,
  });

  final Entry entry;
  final Repeat repeat;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final schedule = scheduleText(
      l10n,
      context.session.dateLocale,
      repeat.schedule,
    );
    final text = entry.auto
        ? (repeat.running ? l10n.repeatFrom(schedule) : l10n.repeatFromStopped)
        : (repeat.running ? schedule : null);
    if (text == null) return const SizedBox.shrink();
    final line = Row(
      children: [
        Icon(Icons.repeat, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
    final manage = repeat.running
        ? TestId(
            'edit-repeat-manage',
            button: true,
            child: TextButton(
              onPressed: onManage,
              child: ButtonLabel(l10n.repeatManage),
            ),
          )
        : null;
    // At large text Manage goes under the line, at its end, as a Timeline
    // row's amount does: the line keeps the sheet's width.
    final stacked = MediaQuery.textScalerOf(context).scale(1) >= 1.3;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: TestId.container(
        'edit-repeat',
        child: stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  line,
                  if (manage != null)
                    Align(alignment: AlignmentDirectional.centerEnd, child: manage),
                ],
              )
            : Row(
                children: [
                  Expanded(child: line),
                  ?manage,
                ],
              ),
      ),
    );
  }
}

/// Typing: digits and at most one decimal mark ("." or ","), with no more
/// decimals than the currency has. A paste (several characters at once) goes
/// in as it is, and the field says when it can't be read.
class AmountInputFormatter extends TextInputFormatter {
  AmountInputFormatter(int decimals)
    : _allowed = decimals == 0
          ? RegExp(r'^[0-9]*$')
          : RegExp('^[0-9]*([.,][0-9]{0,$decimals})?\$');

  final RegExp _allowed;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final pasted = newValue.text.length - oldValue.text.length > 1;
    return pasted || _allowed.hasMatch(newValue.text) ? newValue : oldValue;
  }
}

/// Typing a rate: digits and at most one [mark] (the phone's decimal
/// separator, never a grouping mark), with at most [maxRateDecimals]
/// decimals and [maxRateDigits] digits, leading zeros aside. A paste goes in
/// as it is, and the field says when it can't be read.
class _RateFormatter extends TextInputFormatter {
  _RateFormatter(this.mark)
    : _allowed = RegExp(
        '^[0-9]*(${RegExp.escape(mark)}[0-9]{0,$maxRateDecimals})?\$',
      );

  final String mark;
  final RegExp _allowed;
  static final _leadingZeros = RegExp('^0+');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    final pasted = text.length - oldValue.text.length > 1;
    if (pasted) return newValue;
    final digits = text.replaceAll(mark, '').replaceFirst(_leadingZeros, '');
    return _allowed.hasMatch(text) && digits.length <= maxRateDigits
        ? newValue
        : oldValue;
  }
}
