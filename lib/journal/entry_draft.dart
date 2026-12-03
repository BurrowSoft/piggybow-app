// Feature 43's safety net: the Add or Edit sheet as it stood when a photo
// pick began. Android may close Piggybow while the camera app is open (low
// memory, or "Don't keep activities"): what was typed, and the photo the
// camera took (the picker's lost data), come back at the next start
// (restoreDraft, then HomeShell).
//
// Kept in one file beside the journal, in the app's private support folder,
// so the phone's own backup leaves it out as it does the receipt photos:
// Android's rules name only the journal and the settings, and on an iPhone
// the whole folder is marked out of every backup. Never a journal record,
// so no backup file, CSV or tip request carries it. Gone with Delete all my
// data, with a restore from a backup file, when the pick answers, once the
// sheet has it again, and after a day.

import 'dart:io';

import '../core/clock.dart' show parseWireDate;
import '../money/rate.dart';
import 'category.dart';
import 'entry.dart';
import 'receipt_photos.dart';

/// The sheet's fields as they stood. The amount and the rate are the text
/// in their fields, read again through the sheet's own parsing when it
/// opens: never a number here.
class EntryDraft {
  const EntryDraft({
    required this.type,
    this.editing,
    this.amount = '',
    this.currency,
    this.rate = '',
    this.direction = RateDirection.toHome,
    this.category,
    this.custom,
    this.feeling,
    this.note = '',
    this.date,
    this.goalId,
    this.repeat = 'none',
    this.photo,
    this.picked = const {},
    this.recoverTried = false,
    this.wantId,
  });

  final EntryType type;

  /// The entry being edited (its id); null when adding.
  final String? editing;

  /// The amount's field, as typed.
  final String amount;
  final String? currency;

  /// The rate's field, as typed, and which way it was typed.
  final String rate;
  final RateDirection direction;

  /// A spend's category: a built-in, or one of your own (its id).
  final SpendCategory? category;
  final String? custom;
  final Feeling? feeling;
  final String note;

  /// The entry's day (wireDate), when one was set.
  final String? date;
  final String? goalId;

  /// How a new entry repeats (RepeatChoice.id).
  final String repeat;

  /// The photo as Save would leave it; null for none.
  final String? photo;

  /// The photos picked in the sheet: kept, but no entry names them yet.
  final Set<String> picked;

  /// The camera's photo was being recovered at a start: never tried twice,
  /// as a photo whose copy closed the app once would close it every start.
  final bool recoverTried;

  /// The want a new spend answers (its "Yes, add it"): a sheet that comes
  /// back still answers it, so the want isn't asked about again.
  final String? wantId;

  /// Every photo the draft keeps from the start's sweep.
  Set<String> get photos => {?photo, ...picked};

  /// With [id], the camera's photo recovered, as its photo.
  EntryDraft withPhoto(String id) => _with(photo: id, picked: {...picked, id});

  /// Marked: the camera's photo is being recovered.
  EntryDraft tried() => _with(recoverTried: true);

  EntryDraft _with({String? photo, Set<String>? picked, bool? recoverTried}) => EntryDraft(
    type: type,
    editing: editing,
    amount: amount,
    currency: currency,
    rate: rate,
    direction: direction,
    category: category,
    custom: custom,
    feeling: feeling,
    note: note,
    date: date,
    goalId: goalId,
    repeat: repeat,
    photo: photo ?? this.photo,
    picked: picked ?? this.picked,
    recoverTried: recoverTried ?? this.recoverTried,
    wantId: wantId,
  );

  Map<String, Object?> toJson() => {
    'type': type.name,
    'editing': editing,
    'amount': amount,
    'currency': currency,
    'rate': rate,
    'direction': direction.name,
    'category': category?.name,
    'custom': custom,
    'feeling': feeling?.name,
    'note': note,
    'date': date,
    'goal': goalId,
    'repeat': repeat,
    'photo': photo,
    'picked': [...picked],
    'recover_tried': recoverTried,
    'want': wantId,
  };

  /// The draft [json] holds, or null when any of it is off: an unknown
  /// kind, a field of the wrong type, a date that isn't one, a photo id
  /// that isn't one. Never half a draft.
  static EntryDraft? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    const texts = [
      'editing', 'amount', 'currency', 'rate', 'direction', 'category', 'custom', //
      'feeling', 'note', 'date', 'goal', 'repeat', 'photo', 'want',
    ];
    for (final key in texts) {
      if (json[key] != null && json[key] is! String) return null;
    }
    final type = EntryType.values.asNameMap()[json['type']];
    final direction = RateDirection.values.asNameMap()[json['direction'] ?? RateDirection.toHome.name];
    final category = SpendCategory.values.asNameMap()[json['category']];
    final feeling = Feeling.values.asNameMap()[json['feeling']];
    final currency = json['currency'] as String?;
    final date = json['date'] as String?;
    final photo = json['photo'] as String?;
    final picked = json['picked'] ?? const <Object?>[];
    final tried = json['recover_tried'] ?? false;
    if (type == null ||
        direction == null ||
        (json['category'] != null && category == null) ||
        (json['feeling'] != null && feeling == null) ||
        (currency != null && !RegExp(r'^[A-Z]{3}$').hasMatch(currency)) ||
        (date != null && parseWireDate(date) == null) ||
        (photo != null && !ReceiptPhotos.isId(photo)) ||
        picked is! List<Object?> ||
        !picked.every(ReceiptPhotos.isId) ||
        tried is! bool) {
      return null;
    }
    return EntryDraft(
      type: type,
      editing: json['editing'] as String?,
      amount: json['amount'] as String? ?? '',
      currency: currency,
      rate: json['rate'] as String? ?? '',
      direction: direction,
      category: category,
      custom: json['custom'] as String?,
      feeling: feeling,
      note: json['note'] as String? ?? '',
      date: date,
      goalId: json['goal'] as String?,
      repeat: json['repeat'] as String? ?? 'none',
      photo: photo,
      picked: {for (final id in picked) id as String},
      recoverTried: tried,
      wantId: json['want'] as String?,
    );
  }
}

/// Where the draft is kept: one file beside the journal ([inside]).
class DraftFile {
  DraftFile(this.file);

  /// The file in [support], the folder the journal file is in.
  factory DraftFile.inside(Directory support) => DraftFile(File('${support.path}/$fileName'));

  /// Its name, beside the journal's.
  static const fileName = 'entry_draft.json';

  final File file;

  /// The draft's text, or null when there's none.
  Future<String?> read() async => await file.exists() ? file.readAsString() : null;

  /// Keeps [text] as the draft: written beside it first, then renamed over
  /// it, so the draft is there whole or not at all (an app closed mid-write
  /// leaves the one before, or none).
  Future<void> write(String text) async {
    final part = File('${file.path}.part');
    await part.writeAsString(text, flush: true);
    await part.rename(file.path);
  }

  /// Deletes the draft, and a part a write left; none is fine.
  Future<void> delete() async {
    for (final f in [file, File('${file.path}.part')]) {
      if (await f.exists()) await f.delete();
    }
  }
}
