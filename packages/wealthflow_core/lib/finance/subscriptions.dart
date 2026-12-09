import '../database/app_database.dart';

/// A recurring expense found in the bookings: same payee, similar amount,
/// regular rhythm (Netflix, gym, insurance, rent).
class DetectedSubscription {
  const DetectedSubscription({
    required this.merchant,
    required this.category,
    required this.amount,
    required this.paymentsPerYear,
    required this.lastDate,
    required this.count,
    this.previousAmount,
    this.changedOn,
  });

  final String merchant;
  final String category;

  /// Latest amount charged.
  final double amount;

  /// 12 monthly, 4 quarterly, 1 yearly.
  final int paymentsPerYear;
  final DateTime lastDate;

  /// Bookings that make up the pattern.
  final int count;

  /// Amount before the latest change, if the price changed.
  final double? previousAmount;

  /// Booking day of the first charge at the new price.
  final DateTime? changedOn;

  double get yearly => amount * paymentsPerYear;

  /// Positive when it got more expensive.
  double get priceChange =>
      previousAmount == null ? 0 : amount - previousAmount!;

  String get rhythm => switch (paymentsPerYear) {
    12 => 'monatlich',
    4 => 'vierteljährlich',
    _ => 'jährlich',
  };

  /// The next charge to expect.
  DateTime get nextDate => DateTime(
    lastDate.year,
    lastDate.month + 12 ~/ paymentsPerYear,
    lastDate.day,
  );
}

/// Recurring expenses in [entries] that are still running on [today], most
/// expensive per year first. Irregular spending (groceries, fuel) is left
/// out: amounts must stay within 15 % and the rhythm must be monthly,
/// quarterly or yearly.
List<DetectedSubscription> detectSubscriptions(
  Iterable<LedgerEntry> entries, {
  required DateTime today,
}) {
  final since = DateTime(today.year - 2, today.month, today.day);
  final byPayee = <String, List<LedgerEntry>>{};
  for (final entry in entries) {
    if (entry.isIncome ||
        entry.deletedAt != null ||
        entry.sourceType == 'transfer' ||
        entry.sourceType == 'saving' ||
        entry.merchant.trim().isEmpty ||
        entry.bookingDate.isBefore(since) ||
        entry.bookingDate.isAfter(today)) {
      continue;
    }
    byPayee
        .putIfAbsent(entry.merchant.trim().toLowerCase(), () => [])
        .add(entry);
  }
  final result = <DetectedSubscription>[];
  for (final group in byPayee.values) {
    group.sort((a, b) => a.bookingDate.compareTo(b.bookingDate));
    // One charge per month at most; several are shopping, not a contract.
    final months = {
      for (final entry in group)
        entry.bookingDate.year * 12 + entry.bookingDate.month,
    };
    if (months.length != group.length) continue;
    final gaps = [
      for (var i = 1; i < group.length; i++)
        group[i].bookingDate.difference(group[i - 1].bookingDate).inDays,
    ];
    if (gaps.isEmpty) continue;
    final perYear = _rhythm(gaps);
    if (perYear == null) continue;
    final needed = perYear == 12 ? 3 : 2;
    if (group.length < needed) continue;
    final last = group.last;
    // Still running: the next charge is not overdue by more than half.
    final interval = 365 ~/ perYear;
    if (today.difference(last.bookingDate).inDays > interval * 1.5) continue;
    // Similar amounts; a price change counts, wild swings do not.
    final latest = last.amount;
    final stable = group.where(
      (entry) => (entry.amount - latest).abs() <= latest * .15,
    );
    if (stable.length < needed) continue;
    double? previous;
    DateTime? changedOn;
    for (var i = group.length - 1; i > 0; i--) {
      if ((group[i - 1].amount - group[i].amount).abs() >= .005) {
        previous = group[i - 1].amount;
        changedOn = group[i].bookingDate;
        break;
      }
    }
    result.add(
      DetectedSubscription(
        merchant: last.merchant.trim(),
        category: last.category,
        amount: latest,
        paymentsPerYear: perYear,
        lastDate: last.bookingDate,
        count: group.length,
        previousAmount: previous,
        changedOn: changedOn,
      ),
    );
  }
  result.sort((a, b) => b.yearly.compareTo(a.yearly));
  return result;
}

/// 12, 4 or 1 when every gap fits that rhythm, else null.
int? _rhythm(List<int> gaps) {
  bool all(int low, int high) => gaps.every((gap) => gap >= low && gap <= high);
  if (all(25, 36)) return 12;
  if (all(80, 100)) return 4;
  if (all(350, 380)) return 1;
  return null;
}
