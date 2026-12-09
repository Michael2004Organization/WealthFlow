import '../database/app_database.dart';
import 'budget_period.dart';

/// What a finished month looked like, for the review at the start of the
/// next one.
class MonthReview {
  const MonthReview({
    required this.month,
    required this.income,
    required this.expenses,
    required this.topCategories,
    this.previousSavingsRate,
  });

  final DateTime month;
  final double income;
  final double expenses;

  /// Largest expense categories, biggest first.
  final List<({String category, double amount})> topCategories;

  /// Savings rate of the month before, for the comparison.
  final double? previousSavingsRate;

  double get saved => income - expenses;

  /// Share of income kept, or null without income.
  double? get savingsRate => income <= 0 ? null : saved / income;
}

/// Review of [month] from household bookings; transfers and savings
/// between own accounts do not count.
MonthReview reviewMonth(Iterable<LedgerEntry> entries, DateTime month) {
  final list = entries.toList();
  ({double income, double expenses, Map<String, double> categories}) sum(
    DateTime of,
  ) {
    var income = 0.0;
    var expenses = 0.0;
    final categories = <String, double>{};
    for (final entry in list) {
      if (entry.deletedAt != null ||
          entry.sourceType == 'transfer' ||
          entry.sourceType == 'saving') {
        continue;
      }
      final period = budgetMonthOf(entry.bookingDate, entry.budgetMonth);
      if (period.year != of.year || period.month != of.month) continue;
      if (entry.isIncome) {
        income += entry.amount;
      } else {
        expenses += entry.amount;
        final category = entry.category.isEmpty ? 'Sonstiges' : entry.category;
        categories[category] = (categories[category] ?? 0) + entry.amount;
      }
    }
    return (income: income, expenses: expenses, categories: categories);
  }

  final current = sum(month);
  final before = sum(DateTime(month.year, month.month - 1));
  final top =
      current.categories.entries
          .map((entry) => (category: entry.key, amount: entry.value))
          .toList()
        ..sort((a, b) => b.amount.compareTo(a.amount));
  return MonthReview(
    month: DateTime(month.year, month.month),
    income: current.income,
    expenses: current.expenses,
    topCategories: top.take(3).toList(),
    previousSavingsRate: before.income <= 0
        ? null
        : (before.income - before.expenses) / before.income,
  );
}
