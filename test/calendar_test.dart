import 'package:flutter_test/flutter_test.dart';
import 'package:wealthflow/features/calendar/calendar_page.dart';
import 'package:wealthflow_core/database/app_database.dart';

LedgerEntry _entry(
  String id,
  DateTime date,
  double amount, {
  bool income = false,
  String sourceType = '',
}) => LedgerEntry(
  id: id,
  userId: 'u',
  bookingDate: date,
  amount: amount,
  isIncome: income,
  category: 'Lebensmittel',
  merchant: 'Rewe',
  description: '',
  paymentMethod: '',
  recurrenceId: '',
  sourceType: sourceType,
  sourceId: '',
  vehicleId: '',
  accountId: 'giro',
  accountApplied: true,
  createdAt: date,
  updatedAt: date,
);

void main() {
  test('Buchungen landen am richtigen Tag, Umbuchungen nicht', () {
    final days = calendarItems(
      month: DateTime(2026, 12),
      entries: [
        _entry('a', DateTime(2026, 12, 3), 20),
        _entry('b', DateTime(2026, 12, 3), 1000, income: true),
        _entry('t', DateTime(2026, 12, 4), 50, sourceType: 'transfer'),
        _entry('n', DateTime(2027, 1, 3), 20),
      ],
      orders: const [],
      receipts: const [],
      investmentNames: const {},
      today: DateTime(2026, 12, 20),
    );
    expect(days.keys, [3]);
    expect(days[3]!.map((item) => item.kind), [
      CalendarItemKind.expense,
      CalendarItemKind.income,
    ]);
  });
}
