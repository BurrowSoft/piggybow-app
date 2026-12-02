import 'summary.dart';

/// One category's monthly plan in the current month (feature 37).
class CategoryPlanRow {
  const CategoryPlanRow(this.categoryId, this.spentMinor, this.planMinor);

  final String categoryId;
  final int spentMinor;
  final int planMinor;

  bool get reached => throw UnimplementedError('feature 37');

  int get percent => throw UnimplementedError('feature 37');
}

List<CategoryPlanRow> categoryPlanRows({
  required Period period,
  required String today,
  required List<SummaryEntry> entries,
  required Map<String, int> plans,
  required List<String> order,
}) => throw UnimplementedError('feature 37');
