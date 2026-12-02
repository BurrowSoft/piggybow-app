import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

import '../core/clock.dart';

/// Where a want on the wait list is (feature 35).
enum WantStatus {
  /// On the list: Home asks about it from [Want.dueOn].
  waiting('waiting'),

  /// "Yes, add it": a saved spend ([Want.entryId]) answered it.
  added('added'),

  /// "Let it go": let go on [Want.decidedOn], never counted as spent.
  letGo('let_go');

  const WantStatus(this.id);

  /// The stored value (and the CSV's).
  final String id;

  static WantStatus? fromId(Object? id) =>
      values.where((s) => s.id == id).firstOrNull;
}

/// Something wanted, on the wait list (feature 35): it waits [waitDays]
/// days, then Home asks once whether it's still wanted. Dates are the
/// phone's local days, as wire dates (YYYY-MM-DD), like an entry's.
@immutable
class Want {
  const Want({
    required this.id,
    required this.name,
    this.amountMinor,
    required this.currency,
    required this.waitDays,
    required this.addedOn,
    required this.dueOn,
    this.status = WantStatus.waiting,
    this.decidedOn,
    this.entryId,
    required this.createdAt,
    required this.updatedAt,
  });

  /// The waits offered: a day or a week.
  static const waits = {1, 7};

  /// A name's most characters (as the person sees them).
  static const nameMax = 40;

  final String id;

  /// What it is, as typed (trimmed).
  final String name;

  /// About how much, in [currency]'s minor units; null when not given.
  final int? amountMinor;

  /// The journal's currency when it was added.
  final String currency;

  /// 1 or 7 ([waits]).
  final int waitDays;

  /// The day it went on the list.
  final String addedOn;

  /// The day Home starts asking: [addedOn] + [waitDays], or the day after
  /// an "Ask me tomorrow".
  final String dueOn;

  final WantStatus status;

  /// The day it was answered; null while [waiting].
  final String? decidedOn;

  /// The spend that answered "Yes, add it"; null otherwise.
  final String? entryId;

  final DateTime createdAt;
  final DateTime updatedAt;

  bool get waiting => status == WantStatus.waiting;

  /// Still waiting, and due on [today] (a wire date) or before.
  bool dueBy(String today) => waiting && dueOn.compareTo(today) <= 0;

  Map<String, Object?> toMap() => {
    'name': name,
    'amount_minor': amountMinor,
    'currency': currency,
    'wait_days': waitDays,
    'added_on': addedOn,
    'due_on': dueOn,
    'status': status.id,
    'decided_on': decidedOn,
    'entry_id': entryId,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };

  /// Null for a record this build can't read or never writes (never a
  /// half-read want): a name empty or over [nameMax], an amount not above
  /// 0, another wait, a date that isn't one, a due day not after the day
  /// it was added, an answer without its day (or a day without an answer),
  /// "added" without its spend.
  static Want? fromMap(String id, Map<String, Object?> m) {
    try {
      final name = m['name'];
      final amount = m['amount_minor'];
      final wait = m['wait_days'];
      final status = WantStatus.fromId(m['status']);
      final addedOn = m['added_on'] as String;
      final dueOn = m['due_on'] as String;
      final decidedOn = m['decided_on'] as String?;
      final entryId = m['entry_id'] as String?;
      if (id.isEmpty || name is! String || status == null) return null;
      if (!validName(name) || name != name.trim()) return null;
      if (amount != null && (amount is! int || amount <= 0)) return null;
      if (!waits.contains(wait)) return null;
      if (parseWireDate(addedOn) == null || parseWireDate(dueOn) == null) {
        return null;
      }
      if (dueOn.compareTo(addedOn) <= 0) return null;
      if ((status == WantStatus.waiting) != (decidedOn == null)) return null;
      if (decidedOn != null && parseWireDate(decidedOn) == null) return null;
      if ((status == WantStatus.added) !=
          (entryId != null && entryId.isNotEmpty)) {
        return null;
      }
      return Want(
        id: id,
        name: name,
        amountMinor: amount as int?,
        currency: m['currency'] as String,
        waitDays: wait! as int,
        addedOn: addedOn,
        dueOn: dueOn,
        status: status,
        decidedOn: decidedOn,
        entryId: entryId,
        createdAt: DateTime.parse(m['created_at'] as String).toUtc(),
        updatedAt: DateTime.parse(m['updated_at'] as String).toUtc(),
      );
    } on Object {
      return null;
    }
  }

  /// A name the list takes, once trimmed: not empty, at most [nameMax]
  /// characters.
  static bool validName(String name) {
    final trimmed = name.trim();
    return trimmed.isNotEmpty && trimmed.characters.length <= nameMax;
  }

  Want copyWith({
    String? dueOn,
    WantStatus? status,
    String? decidedOn,
    String? entryId,
    DateTime? updatedAt,
  }) => Want(
    id: id,
    name: name,
    amountMinor: amountMinor,
    currency: currency,
    waitDays: waitDays,
    addedOn: addedOn,
    dueOn: dueOn ?? this.dueOn,
    status: status ?? this.status,
    decidedOn: decidedOn ?? this.decidedOn,
    entryId: entryId ?? this.entryId,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  @override
  bool operator ==(Object other) =>
      other is Want &&
      other.id == id &&
      other.name == name &&
      other.amountMinor == amountMinor &&
      other.currency == currency &&
      other.waitDays == waitDays &&
      other.addedOn == addedOn &&
      other.dueOn == dueOn &&
      other.status == status &&
      other.decidedOn == decidedOn &&
      other.entryId == entryId &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    amountMinor,
    currency,
    waitDays,
    addedOn,
    dueOn,
    status,
    decidedOn,
    entryId,
    createdAt,
    updatedAt,
  );

  @override
  String toString() => 'Want($id, $name, ${status.id}, due $dueOn)';
}
