import 'package:flutter_test/flutter_test.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/goals_and_alerts.dart';

LedgerEntry _entry(
  String id,
  DateTime date,
  double amount, {
  String category = 'Lebensmittel',
  String merchant = 'Rewe',
  bool income = false,
  String recurrenceId = '',
}) => LedgerEntry(
  id: id,
  userId: 'u',
  bookingDate: date,
  amount: amount,
  isIncome: income,
  category: category,
  merchant: merchant,
  description: '',
  paymentMethod: '',
  recurrenceId: recurrenceId,
  sourceType: '',
  sourceId: '',
  vehicleId: '',
  accountId: 'giro',
  accountApplied: true,
  createdAt: date,
  updatedAt: date,
);

void main() {
  test('Notgroschen in Monaten', () {
    expect(emergencyMonths(liquid: 6000, averageMonthlyExpenses: 2000), 3);
    expect(emergencyMonths(liquid: 6000, averageMonthlyExpenses: 0), isNull);
    expect(emergencyMonths(liquid: -500, averageMonthlyExpenses: 2000), 0);
  });

  test('Monate bis zum Vermögensziel', () {
    expect(monthsToGoal(current: 100, goal: 50, monthlySaving: 0), 0);
    expect(monthsToGoal(current: 0, goal: 1000, monthlySaving: 100), 10);
    expect(monthsToGoal(current: 0, goal: 1000, monthlySaving: 0), isNull);
    // With returns the goal comes earlier.
    expect(
      monthsToGoal(
        current: 10000,
        goal: 20000,
        monthlySaving: 100,
        annualReturn: .07,
      )!,
      lessThan(100),
    );
  });

  test('Kategorie deutlich über dem Schnitt', () {
    final today = DateTime(2026, 12, 20);
    final alerts = bookingAlerts([
      for (var back = 1; back <= 3; back++)
        _entry('old$back', DateTime(2026, 12 - back, 5), 200),
      _entry('now', DateTime(2026, 12, 5), 400),
    ], today);
    final above = alerts.whereType<CategoryAboveAverage>().single;
    expect(above.category, 'Lebensmittel');
    expect(above.increase, closeTo(1, 0.001));
  });

  test('doppelte Buchung, aber keine Serie', () {
    final today = DateTime(2026, 12, 20);
    final alerts = bookingAlerts([
      _entry('a', DateTime(2026, 12, 10), 54.2),
      _entry('b', DateTime(2026, 12, 11), 54.2),
      _entry('c', DateTime(2026, 12, 18), 54.2),
      _entry(
        's1',
        DateTime(2026, 12, 1),
        9.99,
        merchant: 'Netflix',
        recurrenceId: 'r',
      ),
      _entry(
        's2',
        DateTime(2026, 12, 2),
        9.99,
        merchant: 'Netflix',
        recurrenceId: 'r',
      ),
    ], today);
    final duplicates = alerts.whereType<PossibleDuplicate>().toList();
    expect(duplicates, hasLength(1));
    expect(
      {duplicates.single.first.id, duplicates.single.second.id},
      {'a', 'b'},
    );
  });

  test('kleine gleiche Beträge sind keine Doppelbuchung', () {
    final alerts = bookingAlerts([
      _entry('k1', DateTime(2026, 12, 10), 3.2, merchant: 'Bäcker'),
      _entry('k2', DateTime(2026, 12, 11), 3.2, merchant: 'Bäcker'),
    ], DateTime(2026, 12, 20));
    expect(alerts.whereType<PossibleDuplicate>(), isEmpty);
  });
}
