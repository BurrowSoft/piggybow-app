import 'summary.dart';

/// One category's monthly plan in the current month (feature 37): what the
/// month's spends in it come to, and the plan. Never an amount past the
/// plan: at or past it, it's [reached] and the bar is full.
class CategoryPlanRow {
  const CategoryPlanRow(this.categoryId, this.spentMinor, this.planMinor);

  final String categoryId;

  /// The month's spends in the category, in the home currency.
  final int spentMinor;

  /// The plan, in the home currency; always above 0.
  final int planMinor;

  /// At or past the plan: "Plan reached".
  bool get reached => spentMinor >= planMinor;

  /// floor(spent × 100 ÷ plan), at most 100: the bar's length only, never
  /// shown as a number.
  int get percent => reached
      ? 100
      : (BigInt.from(spentMinor) * BigInt.from(100) ~/ BigInt.from(planMinor))
            .toInt();
}

/// Summary's rows for [period] (feature 37): one for each category in
/// [order] (the categories shown, in the Add sheet's order) that has a plan
/// in [plans], counting the period's spends in it by their home amount, as
/// By category does. Only the current month (by [today]) has rows: plans
/// are monthly, and a plan has no history to show a past month against.
List<CategoryPlanRow> categoryPlanRows({
  required Period period,
  required String today,
  required List<SummaryEntry> entries,
  required Map<String, int> plans,
  required List<String> order,
}) {
  if (plans.isEmpty ||
      period.kind != PeriodKind.month ||
      period != periodContaining(PeriodKind.month, today)) {
    return const [];
  }
  final spent = <String, int>{};
  for (final e in entries) {
    final category = e.category;
    if (e.type != 'spent' ||
        category == null ||
        !plans.containsKey(category) ||
        !period.contains(e.localDate)) {
      continue;
    }
    spent[category] = (spent[category] ?? 0) + e.amountMinor;
  }
  return [
    for (final id in order)
      if (plans[id] case final plan? when plan > 0)
        CategoryPlanRow(id, spent[id] ?? 0, plan),
  ];
}
