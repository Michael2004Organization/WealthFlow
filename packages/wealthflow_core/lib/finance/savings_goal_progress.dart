import '../database/app_database.dart';
import 'standing_order_schedule.dart';

/// Where a savings goal stands today.
final class SavingsGoalProgress {
  const SavingsGoalProgress({
    required this.goal,
    required this.saved,
    required this.remaining,
    required this.monthsLeft,
    required this.neededPerMonth,
    required this.plannedPerMonth,
    required this.reachedOn,
  });

  final SavingsGoal goal;
  final double saved;
  final double remaining;

  /// Whole months until the target date, at least 1; null without a date.
  final int? monthsLeft;

  /// Monthly rate that reaches the goal in time; null without a date.
  final double? neededPerMonth;

  /// What standing orders already move to the goal's account per month.
  final double plannedPerMonth;

  /// Month in which [plannedPerMonth] reaches the goal; null without one.
  final DateTime? reachedOn;

  bool get reached => remaining <= .005;
  double get ratio => (saved / goal.targetAmount).clamp(0, 1).toDouble();

  bool isOverdue(DateTime today) =>
      !reached &&
      goal.targetDate != null &&
      goal.targetDate!.isBefore(DateTime(today.year, today.month, today.day));

  /// How much is missing per month to be in time, 0 when the plan suffices.
  double get missingPerMonth =>
      ((neededPerMonth ?? 0) - plannedPerMonth).clamp(0, double.infinity);
}

/// [accountBalances] holds the current balances in the base currency. A goal
/// with an account counts its balance, one without its own saved amount.
SavingsGoalProgress savingsGoalProgress(
  SavingsGoal goal, {
  required Map<String, double> accountBalances,
  required Iterable<StandingOrder> orders,
  required DateTime today,
}) {
  final saved = goal.accountId.isEmpty
      ? goal.savedAmount
      : (accountBalances[goal.accountId] ?? 0).clamp(0, double.infinity);
  final remaining = (goal.targetAmount - saved).clamp(0, double.infinity);
  final day = DateTime(today.year, today.month, today.day);
  final target = goal.targetDate;
  int? months;
  if (target != null) {
    months = (target.year - day.year) * 12 + target.month - day.month;
    if (target.day < day.day) months--;
    if (months < 1) months = 1;
  }
  final planned = goal.accountId.isEmpty
      ? 0.0
      : orders
            .where(
              (order) =>
                  order.deletedAt == null &&
                  order.targetAccountId == goal.accountId &&
                  (order.kind == 'transfer' || order.kind == 'saving') &&
                  (order.endDate == null || !order.endDate!.isBefore(day)),
            )
            .fold<double>(
              0,
              (sum, order) =>
                  sum + order.amount / standingOrderStep(order.interval),
            );
  return SavingsGoalProgress(
    goal: goal,
    saved: saved.toDouble(),
    remaining: remaining.toDouble(),
    monthsLeft: months,
    neededPerMonth: months == null ? null : remaining / months,
    plannedPerMonth: planned,
    reachedOn: planned <= 0 || remaining <= .005
        ? null
        : DateTime(day.year, day.month + (remaining / planned).ceil()),
  );
}
