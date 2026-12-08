import 'package:flutter/material.dart';

import '../../core/action_snack.dart';
import '../../core/services.dart';
import '../../goal/round_up.dart';
import '../../journal/entry.dart';
import '../../journal/journal_store.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../money/money.dart';
import '../../pig/pig_mood.dart' show PigReaction;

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
/// "Round up and save $0.60 toward Bike?", and its action, "Save $0.60"
/// (showActionSnack: by touch it goes by itself after [actionSnackTime];
/// after a key, or while the phone reads the screen aloud, it stays until
/// it's used, closed or replaced by the next one; after a key, the focus
/// then goes where [focusAfter] says).
Future<void> sayAdded(
  AppServices services,
  Entry added, {
  required ScaffoldMessengerState? messenger,
  required AppLocalizations l10n,
  required String locale,
  ActionSnackFocus focusAfter = const ActionSnackFocus(),
}) async {
  final offer = await _offerOrNone(services.journal, added);
  if (messenger == null || !messenger.mounted) return;
  messenger.hideCurrentSnackBar();
  if (offer == null) {
    messenger.showSnackBar(SnackBar(content: Text(l10n.addedSnack)));
    return;
  }
  final amount = formatMoney(offer.amountMinor, offer.currency, locale);
  await showActionSnack(
    messenger,
    // Keyed by the spend: a snack bar's hero tag comes from its content, so
    // an offer still up on another tab never shares one with this.
    key: ValueKey('round-up-${added.id}'),
    // "Added." a sentence of its own, then the offer.
    lines: [l10n.addedSnackLead, l10n.addedRoundUp(amount, offer.goal.name)],
    action: l10n.addedRoundUpSave(amount),
    actionId: 'added-round-up-save',
    onAction: () =>
        _saveAndSay(services, offer, messenger: messenger, l10n: l10n),
    focusAfter: focusAfter,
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
