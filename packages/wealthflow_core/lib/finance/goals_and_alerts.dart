import 'dart:math' as math;

import '../database/app_database.dart';
import 'budget_period.dart';

/// How many months of spending the readily available money would cover.
///
/// Returns null without spending to compare against, and 0 when the money is
/// overdrawn.
double? emergencyMonths({
  required double liquid,
  required double averageMonthlyExpenses,
}) => averageMonthlyExpenses <= 0
    ? null
    : math.max(0, liquid) / averageMonthlyExpenses;

/// Months until [current] reaches [goal] when [monthlySaving] is added every
/// month and everything grows by [annualReturn] (e.g. 0.05 for 5 %).
///
/// 0 when the goal is already reached; null when it is never reached with
/// these figures or not within 100 years.
int? monthsToGoal({
  required double current,
  required double goal,
  required double monthlySaving,
  double annualReturn = 0,
}) {
  if (current >= goal) return 0;
  final monthlyReturn = math.pow(1 + annualReturn, 1 / 12) - 1;
  var value = current;
  for (var month = 1; month <= 1200; month++) {
    value = value * (1 + monthlyReturn) + monthlySaving;
    if (value >= goal) return month;
    if (monthlySaving <= 0 && monthlyReturn <= 0) return null;
  }
  return null;
}

/// Something unusual in the bookings that is worth a look.
sealed class BookingAlert {
  const BookingAlert();
}

/// A category is clearly above its usual monthly amount.
class CategoryAboveAverage extends BookingAlert {
  const CategoryAboveAverage(this.category, this.amount, this.average);

  final String category;
  final double amount;
  final double average;

  /// How much more than usual, e.g. 0.6 for 60 %.
  double get increase => amount / average - 1;
}

/// Two bookings that look like the same payment twice.
class PossibleDuplicate extends BookingAlert {
  const PossibleDuplicate(this.first, this.second);

  final LedgerEntry first;
  final LedgerEntry second;
}

/// Unusual bookings around [today]:
///
/// * expense categories of the current month that are at least 50 % and
///   [minExtra] euros above their average of the three months before;
/// * two bookings with the same amount, direction and merchant (or
///   description) within three days, in the last 30 days. Series and
///   transfers are left out, they repeat on purpose, and so are amounts
///   under [minDuplicate] euros: two coffees at the same price are normal.
List<BookingAlert> bookingAlerts(
  Iterable<LedgerEntry> entries,
  DateTime today, {
  double minExtra = 50,
  double minDuplicate = 20,
}) {
  final list = [
    for (final entry in entries)
      if (entry.deletedAt == null &&
          entry.sourceType != 'transfer' &&
          entry.sourceType != 'saving')
        entry,
  ];
  final alerts = <BookingAlert>[];

  // Categories above their average.
  final month = DateTime(today.year, today.month);
  final current = <String, double>{};
  final before = <String, double>{};
  for (final entry in list) {
    if (entry.isIncome || entry.category.isEmpty) continue;
    final period = budgetMonthOf(entry.bookingDate, entry.budgetMonth);
    final back = (month.year - period.year) * 12 + month.month - period.month;
    if (back == 0) {
      current[entry.category] = (current[entry.category] ?? 0) + entry.amount;
    } else if (back >= 1 && back <= 3) {
      before[entry.category] = (before[entry.category] ?? 0) + entry.amount;
    }
  }
  for (final MapEntry(key: category, value: amount) in current.entries) {
    final average = (before[category] ?? 0) / 3;
    if (average > 0 &&
        amount >= average * 1.5 &&
        amount - average >= minExtra) {
      alerts.add(CategoryAboveAverage(category, amount, average));
    }
  }

  // Possible duplicates.
  final recent = [
    for (final entry in list)
      if (entry.recurrenceId.isEmpty &&
          !entry.bookingDate.isAfter(today) &&
          today.difference(entry.bookingDate).inDays <= 30)
        entry,
  ]..sort((a, b) => a.bookingDate.compareTo(b.bookingDate));
  String who(LedgerEntry entry) =>
      (entry.merchant.isNotEmpty ? entry.merchant : entry.description)
          .trim()
          .toLowerCase();
  final paired = <String>{};
  for (var i = 0; i < recent.length; i++) {
    for (var j = i + 1; j < recent.length; j++) {
      final a = recent[i];
      final b = recent[j];
      if (b.bookingDate.difference(a.bookingDate).inDays > 3) break;
      if (paired.contains(a.id) || paired.contains(b.id)) continue;
      if (a.amount >= minDuplicate &&
          a.amount == b.amount &&
          a.isIncome == b.isIncome &&
          who(a).isNotEmpty &&
          who(a) == who(b)) {
        alerts.add(PossibleDuplicate(a, b));
        paired.addAll([a.id, b.id]);
      }
    }
  }
  return alerts;
}
