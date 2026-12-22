import '../database/app_database.dart';
import 'standing_order_schedule.dart';

/// Balance at the end of a day, in the base currency.
typedef CashflowDay = ({DateTime date, double balance});

final class CashflowMonth {
  const CashflowMonth({
    required this.month,
    required this.income,
    required this.expenses,
    required this.endBalance,
  });

  final DateTime month;
  final double income;
  final double expenses;
  final double endBalance;
}

final class CashflowForecast {
  const CashflowForecast({required this.days, required this.months});

  /// Starts with today.
  final List<CashflowDay> days;
  final List<CashflowMonth> months;

  CashflowDay get lowest =>
      days.reduce((a, b) => b.balance < a.balance ? b : a);

  /// The first day below zero, or null.
  CashflowDay? get firstNegative =>
      days.where((day) => day.balance < -.005).firstOrNull;
}

/// How the balance of some accounts develops from what is already known:
/// bookings dated in the future and standing orders, plus
/// [everydayPerMonth] spread evenly over the days.
///
/// [balances] holds the current balance per account id. Money moved between
/// these accounts changes nothing. [toBase] converts an amount of an account
/// into the base currency.
CashflowForecast forecastCashflow({
  required Map<String, double> balances,
  required List<LedgerEntry> entries,
  required List<StandingOrder> orders,
  required DateTime now,
  required DateTime through,
  double everydayPerMonth = 0,
  double Function(double amount, String accountId)? toBase,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final end = DateTime(through.year, through.month, through.day);
  double convert(double amount, String accountId) =>
      toBase == null ? amount : toBase(amount, accountId);

  final income = <DateTime, double>{};
  final expenses = <DateTime, double>{};
  void book(DateTime date, double amount, {required bool isIncome}) {
    final day = DateTime(date.year, date.month, date.day);
    final target = isIncome ? income : expenses;
    target[day] = (target[day] ?? 0) + amount;
  }

  final planned = entries
      .where(
        (entry) =>
            entry.deletedAt == null &&
            entry.bookingDate.isAfter(now) &&
            balances.containsKey(entry.accountId),
      )
      .toList();
  // Both sides of a transfer between the shown accounts cancel out.
  final sides = <String, int>{};
  for (final entry in planned) {
    if (_isTransfer(entry.sourceType) && entry.sourceId.isNotEmpty) {
      sides[entry.sourceId] = (sides[entry.sourceId] ?? 0) + 1;
    }
  }
  for (final entry in planned) {
    if (_isTransfer(entry.sourceType) && (sides[entry.sourceId] ?? 0) > 1) {
      continue;
    }
    book(
      entry.bookingDate,
      convert(entry.amount, entry.accountId),
      isIncome: entry.isIncome,
    );
  }
  for (final order in orders) {
    if (order.deletedAt != null) continue;
    final from = balances.containsKey(order.accountId);
    final to =
        _isTransfer(order.kind) && balances.containsKey(order.targetAccountId);
    if (from == to) continue;
    final last = order.lastDueDate;
    for (final date in standingOrderDueDates(
      interval: order.interval,
      dayOfMonth: order.dayOfMonth,
      start: order.startDate,
      end: order.endDate,
      after: last != null && last.isAfter(today) ? last : today,
      lastBooked: last,
      through: end,
    )) {
      book(
        date,
        convert(order.amount, from ? order.accountId : order.targetAccountId),
        isIncome: to || order.kind == 'income',
      );
    }
  }

  var balance = balances.values.fold<double>(0, (sum, value) => sum + value);
  final days = <CashflowDay>[(date: today, balance: balance)];
  final months = <CashflowMonth>[];
  var monthIncome = 0.0;
  var monthExpenses = 0.0;
  for (
    var day = DateTime(today.year, today.month, today.day + 1);
    !day.isAfter(end);
    day = DateTime(day.year, day.month, day.day + 1)
  ) {
    final daysInMonth = DateTime(day.year, day.month + 1, 0).day;
    final received = income[day] ?? 0;
    final spent = (expenses[day] ?? 0) + everydayPerMonth / daysInMonth;
    balance += received - spent;
    monthIncome += received;
    monthExpenses += spent;
    days.add((date: day, balance: balance));
    if (day.day == daysInMonth || day == end) {
      months.add(
        CashflowMonth(
          month: DateTime(day.year, day.month),
          income: monthIncome,
          expenses: monthExpenses,
          endBalance: balance,
        ),
      );
      monthIncome = 0;
      monthExpenses = 0;
    }
  }
  return CashflowForecast(days: days, months: months);
}

/// What is usually spent per month beyond standing orders and series: the
/// median of the last three full months, so one big purchase does not
/// distort it. Months before the first booking are left out.
double usualEverydaySpending(
  Iterable<LedgerEntry> entries, {
  required Set<String> accountIds,
  required DateTime now,
  double Function(double amount, String accountId)? toBase,
}) {
  final own = entries
      .where(
        (entry) =>
            entry.deletedAt == null && accountIds.contains(entry.accountId),
      )
      .toList();
  if (own.isEmpty) return 0;
  final first = own
      .map((entry) => entry.bookingDate)
      .reduce((a, b) => a.isBefore(b) ? a : b);
  final sums = <double>[];
  for (var back = 1; back <= 3; back++) {
    final start = DateTime(now.year, now.month - back);
    final end = DateTime(start.year, start.month + 1);
    if (!first.isBefore(end)) continue;
    sums.add(
      own
          .where(
            (entry) =>
                !entry.isIncome &&
                entry.recurrenceId.isEmpty &&
                !_isTransfer(entry.sourceType) &&
                !entry.bookingDate.isBefore(start) &&
                entry.bookingDate.isBefore(end),
          )
          .fold<double>(
            0,
            (sum, entry) =>
                sum +
                (toBase == null
                    ? entry.amount
                    : toBase(entry.amount, entry.accountId)),
          ),
    );
  }
  if (sums.isEmpty) return 0;
  sums.sort();
  final middle = sums.length ~/ 2;
  return sums.length.isOdd
      ? sums[middle]
      : (sums[middle - 1] + sums[middle]) / 2;
}

bool _isTransfer(String type) => type == 'transfer' || type == 'saving';
