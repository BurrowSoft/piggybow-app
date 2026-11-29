import 'package:flutter/material.dart';

import '../../core/semantics_id.dart';
import '../../journal/category.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../theme/theme.dart';

/// How many columns a category grid takes: the most, from [maxColumns] down
/// to 1, at which every word of every label fits its cell whole, at the
/// person's own text size and in the labels' real [style]. Labels are never
/// made smaller than the size someone chose: at large text, or with long
/// words (German's), the grid takes fewer columns instead. A cell is its
/// share of [width] less the 8 dp gaps, less its own 8 dp padding each side.
int categoryGridColumns(
  BuildContext context, {
  required Iterable<String> labels,
  required TextStyle? style,
  required double width,
  int maxColumns = 3,
}) {
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  var widest = 0.0;
  for (final label in labels) {
    for (final word in label.split(RegExp(r'\s+'))) {
      if (word.isEmpty) continue;
      final painter = TextPainter(
        text: TextSpan(text: word, style: style),
        textScaler: scaler,
        textDirection: direction,
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
  }
  for (var columns = maxColumns; columns > 1; columns--) {
    final cell = (width - 8 * (columns - 1)) / columns - 16;
    if (widest <= cell) return columns;
  }
  return 1;
}

/// The nine categories, as many to a row as their words allow whole at the
/// person's text size (categoryGridColumns); each row as tall as its
/// tallest label, and a short last row keeps the same cell width. A
/// repeat's page uses it; each cell's Semantics id is
/// `<idPrefix>-<category id>`.
class CategoryGrid extends StatelessWidget {
  const CategoryGrid({
    super.key,
    required this.selected,
    required this.onPick,
    this.idPrefix = 'add-cat',
  });

  final SpendCategory? selected;
  final ValueChanged<SpendCategory> onPick;
  final String idPrefix;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    const all = SpendCategory.values;
    return LayoutBuilder(
      builder: (context, box) {
        final columns = categoryGridColumns(
          context,
          labels: [for (final c in all) c.label(l10n)],
          style: theme.textTheme.bodySmall,
          width: box.maxWidth,
        );
        Widget cell(SpendCategory c) => TestId(
          '$idPrefix-${c.id}',
          button: true,
          selected: selected == c,
          child: Material(
            color: selected == c
                ? context.palette.pillBackground
                : theme.colorScheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: selected == c ? accent : theme.colorScheme.outlineVariant,
                width: selected == c ? 2 : 1,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onPick(c),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 72),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(c.icon, color: selected == c ? accent : null),
                      const SizedBox(height: 4),
                      Text(
                        c.label(l10n),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        return Column(
          children: [
            for (var row = 0; row < all.length; row += columns)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < columns; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: row + i < all.length
                              ? cell(all[row + i])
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
