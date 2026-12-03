import 'package:flutter/widgets.dart';

/// The pig's outfits (feature 46, Plus): one at a time, each an SVG on the
/// faces' own 200 × 200 canvas, drawn over whichever face shows, in a zone
/// of the head the four faces share, so no face is ever redrawn.
enum PigOutfit {
  scarf('scarf'),
  beanie('beanie'),
  bow('bow'),
  sunglasses('sunglasses'),
  partyHat('party_hat'),
  santaHat('santa_hat');

  const PigOutfit(this.id);

  /// The stored value (this phone's prefs, a backup's).
  final String id;

  /// Its layer.
  String get asset => 'assets/pig/outfits/$id.svg';

  /// Offered and worn only in its season ([santaSeason]).
  bool get seasonal => this == santaHat;

  static PigOutfit? fromId(Object? id) =>
      values.where((o) => o.id == id).firstOrNull;
}

/// The Santa hat's season, on the phone's calendar: 1 December to 6 January.
bool santaSeason(DateTime day) =>
    day.month == DateTime.december ||
    (day.month == DateTime.january && day.day <= 6);

/// What the outfit sheet offers on [today]: the Santa hat only in its season.
List<PigOutfit> offeredOutfits(DateTime today) => [
  for (final o in PigOutfit.values)
    if (!o.seasonal || santaSeason(today)) o,
];

/// What the pig wears: the [chosen] outfit while Plus is on, a seasonal one
/// only in its season; nothing otherwise.
PigOutfit? wornOutfit(
  PigOutfit? chosen, {
  required bool plusActive,
  required DateTime today,
}) {
  if (chosen == null || !plusActive) return null;
  if (chosen.seasonal && !santaSeason(today)) return null;
  return chosen;
}

/// The outfit the pig wears now, for every PigView below it (the app puts
/// it above all its routes). A PigView with none above it wears none.
class PigOutfitScope extends InheritedWidget {
  const PigOutfitScope({super.key, required this.outfit, required super.child});

  final PigOutfit? outfit;

  static PigOutfit? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PigOutfitScope>()?.outfit;

  @override
  bool updateShouldNotify(PigOutfitScope oldWidget) =>
      oldWidget.outfit != outfit;
}
