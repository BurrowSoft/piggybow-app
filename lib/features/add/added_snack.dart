import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../goal/round_up.dart';
import '../../journal/entry.dart';
import '../../journal/journal_store.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../money/money.dart';
import '../../pig/pig_mood.dart' show PigReaction;

/// How long the round-up offer shows: longer than "Added" alone (Flutter's
/// 4 s), to read it and decide.
const roundUpOfferShows = Duration(seconds: 6);

/// The round-up to offer for [added], as the journal stands now: Me →
/// Round-up saves, the home currency, and the goal a save goes to by
/// default (roundUpOffer decides). After a save, or with the switch off,
/// nothing more is read.
Future<RoundUpOffer?> roundUpOfferFor(JournalStore journal, Entry added) async {
  if (added.type != EntryType.spent || !await journal.roundUpOn()) return null;
  return roundUpOffer(
    on: true,
    added: added,
    home: await journal.currency(),
    goal: await journal.activeGoal(),
  );
}

/// "Save {amount}": [offer] as a save to the goal it names (even if another
/// goal became the default since), dated today, in the home currency, with
/// no feeling and no note: the app never writes a note for the person.
Future<Entry> saveRoundUp(AppServices services, RoundUpOffer offer) =>
    services.journal.addEntry(
      type: EntryType.saved,
      amountMinor: offer.amountMinor,
      currency: offer.currency,
      localDate: services.localDay.todayWire,
      goalId: offer.goal.id,
    );

/// After an add from the sheet: "Added" on [messenger] (read out), in place
/// of whatever it showed. After a spend, with Round-up saves on and a goal
/// to save to, the same snack bar goes on with the offer (feature 28):
/// "Round up and save $0.60 toward Bike?", and its action, "Save $0.60".
/// It goes by itself after [roundUpOfferShows]; while the phone reads the
/// screen aloud ([readAloud]), it stays until it's used, swiped away or
/// replaced by the next one.
Future<void> sayAdded(
  AppServices services,
  Entry added, {
  required ScaffoldMessengerState? messenger,
  required AppLocalizations l10n,
  required String locale,
  required bool readAloud,
}) async {
  final offer = await _offerOrNone(services.journal, added);
  if (messenger == null || !messenger.mounted) return;
  messenger.hideCurrentSnackBar();
  if (offer == null) {
    messenger.showSnackBar(SnackBar(content: Text(l10n.addedSnack)));
    return;
  }
  final amount = formatMoney(offer.amountMinor, offer.currency, locale);
  messenger.showSnackBar(
    SnackBar(
      // Keyed by the spend: a snack bar's hero tag comes from its content,
      // so an offer still up on another tab never shares one with this.
      content: Column(
        key: ValueKey('round-up-${added.id}'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.addedSnack),
          const SizedBox(height: 4),
          Text(l10n.addedRoundUp(amount, offer.goal.name)),
        ],
      ),
      action: _IdSnackBarAction(
        id: 'added-round-up-save',
        label: l10n.addedRoundUpSave(amount),
        onPressed: () => unawaited(
          _saveAndSay(services, offer, messenger: messenger, l10n: l10n),
        ),
      ),
      // The button on its own line, under the offer, at every text size:
      // the snack bar weighs the label unscaled, so beside the offer at
      // large text it would leave the words too little room.
      actionOverflowThreshold: 0,
      duration: roundUpOfferShows,
      persist: readAloud,
    ),
  );
}

/// [roundUpOfferFor], or none when the journal can't say: the entry is in,
/// so "Added" shows all the same (the failure is reported).
Future<RoundUpOffer?> _offerOrNone(JournalStore journal, Entry added) async {
  try {
    return await roundUpOfferFor(journal, added);
  } on Object catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'round-up offer',
      ),
    );
    return null;
  }
}

/// The offer's action: the save, and the pig answers it as any save. A
/// store failure says so on [messenger] instead, and is reported.
Future<void> _saveAndSay(
  AppServices services,
  RoundUpOffer offer, {
  required ScaffoldMessengerState? messenger,
  required AppLocalizations l10n,
}) async {
  try {
    await saveRoundUp(services, offer);
  } on Object catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'round-up save',
      ),
    );
    if (messenger != null && messenger.mounted) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.errGeneric)));
    }
    return;
  }
  services.lastAdd.value = PigReaction.save;
}

/// A snack bar's action under a TestId. A SnackBar takes only a
/// SnackBarAction, so this is one: it shows the standard action (its
/// colours, its one tap, the snack bar put away after it) inside the id.
class _IdSnackBarAction extends SnackBarAction {
  const _IdSnackBarAction({
    required this.id,
    required super.label,
    required super.onPressed,
  });

  final String id;

  @override
  State<_IdSnackBarAction> createState() => _IdSnackBarActionState();
}

class _IdSnackBarActionState extends State<_IdSnackBarAction> {
  @override
  Widget build(BuildContext context) => TestId(
    widget.id,
    button: true,
    child: SnackBarAction(label: widget.label, onPressed: widget.onPressed),
  );
}
