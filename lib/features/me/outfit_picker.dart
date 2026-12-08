import 'package:flutter/material.dart';

import '../../core/app_dialog.dart';
import '../../core/fit_text.dart';
import '../../core/semantics_id.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../pig/pig_mood.dart';
import '../../pig/pig_outfit.dart';
import '../../theme/theme.dart';
import '../pig/pig_view.dart';

/// Me → Your pig → Outfit (feature 46, Plus): None, and the outfits on offer
/// today, each worn by the calm pig.

/// An outfit's name.
String outfitName(AppLocalizations l10n, PigOutfit outfit) => switch (outfit) {
  PigOutfit.scarf => l10n.outfitScarf,
  PigOutfit.beanie => l10n.outfitBeanie,
  PigOutfit.bow => l10n.outfitBow,
  PigOutfit.sunglasses => l10n.outfitSunglasses,
  PigOutfit.partyHat => l10n.outfitPartyHat,
  PigOutfit.santaHat => l10n.outfitSantaHat,
};

/// Me → Outfit's subtitle: what the pig wears; while Plus is off with one
/// chosen (and in its season), that it comes back with Plus; else None.
String outfitRowSubtitle(
  AppLocalizations l10n, {
  required PigOutfit? chosen,
  required bool plusActive,
  required DateTime today,
}) {
  final worn = wornOutfit(chosen, plusActive: plusActive, today: today);
  if (worn != null) return outfitName(l10n, worn);
  if (chosen != null &&
      !plusActive &&
      (!chosen.seasonal || santaSeason(today))) {
    return l10n.outfitComesBack(outfitName(l10n, chosen), chosen.id);
  }
  return l10n.outfitNone;
}

/// The sheet, with [worn] selected and [offered] after None. Returns the
/// tapped outfit (a record, so None, null, isn't a dismissal), or null when
/// dismissed.
Future<({PigOutfit? outfit})?> pickOutfit(
  BuildContext context, {
  required PigOutfit? worn,
  required List<PigOutfit> offered,
}) => showAppSheet<({PigOutfit? outfit})>(
  context: context,
  builder: (context) => _OutfitSheet(worn: worn, offered: offered),
);

class _OutfitSheet extends StatelessWidget {
  const _OutfitSheet({required this.worn, required this.offered});

  final PigOutfit? worn;
  final List<PigOutfit> offered;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tiles = <PigOutfit?>[null, ...offered];
    return TestId.container(
      'outfit-sheet',
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: WholeWordsText(
                  l10n.outfitSheetTitle,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: 12),
              // Two tiles a row on a phone, three from 400 dp: room for the
              // longest name whole ("Weihnachtsmütze") at any text size.
              LayoutBuilder(
                builder: (context, box) {
                  final columns = box.maxWidth >= 400 ? 3 : 2;
                  const gap = 8.0;
                  final width = (box.maxWidth - gap * (columns - 1)) / columns;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final o in tiles)
                        SizedBox(
                          width: width,
                          child: _Tile(outfit: o, selected: o == worn),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: TestId('outfit-more', child: _MoreLine()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The sheet's last line, quiet (F-OUTFIT-MORE): more outfits come with
/// updates, and the calm pig after it, about the text's height. The pig is
/// our own drawing (no emoji: the same on every phone, and in the goldens),
/// decorative. The last word and the pig are one unbreakable piece (a
/// no-break space doesn't hold an inline widget to its word), so a wrapped
/// line never leaves the pig alone. Read as the sentence alone. Words stay
/// whole, as in [WholeWordsText].
class _MoreLine extends StatelessWidget {
  const _MoreLine();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final text = l10n.outfitMore;
    final cut = text.lastIndexOf(' ') + 1;
    // Unscaled: the text scaler scales a WidgetSpan's child with the text.
    final pig = (style?.fontSize ?? 12) * 1.3;
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) => Text.rich(
          TextSpan(
            children: [
              TextSpan(text: text.substring(0, cut)),
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: Row(
                  key: const ValueKey('outfit-more-end'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      text.substring(cut),
                      style: style,
                      textScaler: TextScaler.noScaling,
                    ),
                    SizedBox(width: pig / 4),
                    PigView(mood: PigMood.calm, size: pig, plain: true),
                  ],
                ),
              ),
            ],
          ),
          style: style,
          textAlign: TextAlign.center,
          textScaler: wholeWordsScaler(
            context,
            texts: [text],
            style: style,
            available: box.maxWidth,
          ),
        ),
      ),
    );
  }
}

/// One choice: the calm pig wearing it, its name, and the Plus pill on an
/// outfit; a ring when it's the one worn.
class _Tile extends StatelessWidget {
  const _Tile({required this.outfit, required this.selected});

  final PigOutfit? outfit;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final palette = context.palette;
    final o = outfit;
    return TestId(
      'outfit-${o?.id ?? 'none'}',
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).pop((outfit: o)),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? theme.colorScheme.primary : Colors.transparent,
              width: 2,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              o == null
                  ? const PigView(mood: PigMood.calm, size: 64, plain: true)
                  : PigView(mood: PigMood.calm, size: 64, outfit: o),
              const SizedBox(height: 4),
              WholeWordsText(
                o == null ? l10n.outfitNone : outfitName(l10n, o),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              if (o != null) ...[
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: palette.pillBackground,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    l10n.themePlusLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: palette.accent,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
