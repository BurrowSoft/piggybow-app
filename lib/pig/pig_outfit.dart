import 'package:flutter/widgets.dart';

/// The pig's outfits (feature 46, Plus). Not built yet (tests first).
enum PigOutfit {
  scarf('scarf'),
  beanie('beanie'),
  bow('bow'),
  sunglasses('sunglasses'),
  partyHat('party_hat'),
  santaHat('santa_hat');

  const PigOutfit(this.id);

  final String id;

  String get asset => throw UnimplementedError('feature 46');

  static PigOutfit? fromId(Object? id) =>
      throw UnimplementedError('feature 46');
}

bool santaSeason(DateTime day) => throw UnimplementedError('feature 46');

List<PigOutfit> offeredOutfits(DateTime today) =>
    throw UnimplementedError('feature 46');

PigOutfit? wornOutfit(
  PigOutfit? chosen, {
  required bool plusActive,
  required DateTime today,
}) => throw UnimplementedError('feature 46');

/// The outfit the pig wears now, for every PigView below it.
class PigOutfitScope extends InheritedWidget {
  const PigOutfitScope({super.key, required this.outfit, required super.child});

  final PigOutfit? outfit;

  static PigOutfit? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PigOutfitScope>()?.outfit;

  @override
  bool updateShouldNotify(PigOutfitScope oldWidget) =>
      oldWidget.outfit != outfit;
}
