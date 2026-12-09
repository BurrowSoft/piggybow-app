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

/// The categories [ids] (built-ins by id, your own by theirs: see
/// offeredCategories), as many to a row as their words allow whole at the
/// person's text size (categoryGridColumns); each row as tall as its
/// tallest label, and a short last row keeps the same cell width. A
/// repeat's page uses it; each cell's Semantics id is
/// `<idPrefix>-<category id>` for a built-in and `<idPrefix>-custom-<n>`
/// for your own (n: its place among [customs], from 1, as on the Add sheet).
class CategoryGrid extends StatelessWidget {
  const CategoryGrid({
    super.key,
    required this.ids,
    required this.selected,
    required this.onPick,
    this.customs = const [],
    this.idPrefix = 'add-cat',
  });

  final List<String> ids;
  final String? selected;
  final ValueChanged<String> onPick;

  /// Your own categories, oldest first: their names, icons and numbers.
  final List<CustomCategory> customs;
  final String idPrefix;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final byId = {for (final c in customs) c.id: c};
    final number = {for (final (i, c) in customs.indexed) c.id: i + 1};
    return LayoutBuilder(
      builder: (context, box) {
        final columns = categoryGridColumns(
          context,
          labels: [for (final id in ids) categoryName(l10n, id, byId)],
          style: theme.textTheme.bodySmall,
          width: box.maxWidth,
        );
        Widget cell(String id) {
          final on = selected == id;
          return TestId(
            number.containsKey(id)
                ? '$idPrefix-custom-${number[id]}'
                : '$idPrefix-$id',
            button: true,
            selected: on,
            child: Material(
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
                borderRadius: BorderRadius.circular(12),
                onTap: () => onPick(id),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 72),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(categoryIcon(id, byId), color: on ? accent : null),
                        const SizedBox(height: 4),
                        Text(
                          categoryName(l10n, id, byId),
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
        }

        return Column(
          children: [
            for (var row = 0; row < ids.length; row += columns)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < columns; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: row + i < ids.length
                              ? cell(ids[row + i])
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
