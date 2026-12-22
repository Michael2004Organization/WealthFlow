import 'package:flutter_test/flutter_test.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/cashflow_forecast.dart';

final _now = DateTime(2026, 5, 20, 14);

LedgerEntry _entry(
  DateTime date,
  double amount, {
  bool income = false,
  String account = 'giro',
  String type = 'manual',
  String source = '',
  String series = '',
}) => LedgerEntry(
  id: '$account-$date-$amount',
  userId: 'u',
  bookingDate: date,
  amount: amount,
  isIncome: income,
  category: '',
  merchant: '',
  description: '',
  paymentMethod: '',
  recurrenceId: series,
  sourceType: type,
  sourceId: source,
  vehicleId: '',
  accountId: account,
  accountApplied: false,
  createdAt: _now,
  updatedAt: _now,
);

StandingOrder _order(
  double amount,
  int day, {
  String kind = 'expense',
  String target = '',
  DateTime? last,
}) => StandingOrder(
  id: '$kind$day',
  userId: 'u',
  accountId: 'giro',
  targetAccountId: target,
  kind: kind,
  amount: amount,
  category: '',
  merchant: '',
  description: '',
  paymentMethod: '',
  interval: 'monthly',
  dayOfMonth: day,
  startDate: DateTime(2026),
  lastDueDate: last,
  createdAt: _now,
  updatedAt: _now,
);

void main() {
  CashflowForecast run({
    Map<String, double> balances = const {'giro': 500},
    List<LedgerEntry> entries = const [],
    List<StandingOrder> orders = const [],
    double everyday = 0,
  }) => forecastCashflow(
    balances: balances,
    entries: entries,
    orders: orders,
    now: _now,
    through: DateTime(2026, 7, 31),
    everydayPerMonth: everyday,
  );

  test('Gehalt und Miete: Minus dazwischen wird gefunden', () {
    final forecast = run(
      orders: [
        _order(800, 1, last: DateTime(2026, 5, 1)),
        _order(1000, 15, kind: 'income', last: DateTime(2026, 5, 15)),
      ],
    );
    expect(forecast.firstNegative, (
      date: DateTime(2026, 6, 1),
      balance: -300.0,
    ));
    expect(forecast.months.map((month) => month.endBalance), [500, 700, 900]);
    expect(forecast.months[1].income, 1000);
    expect(forecast.months[1].expenses, 800);
    expect(forecast.days.last.date, DateTime(2026, 7, 31));
  });

  test('gebuchte und vergangene Beträge zählen nicht noch einmal', () {
    final forecast = run(
      entries: [
        _entry(DateTime(2026, 5, 20), 100),
        _entry(DateTime(2026, 5, 21), 40),
      ],
    );
    expect(forecast.days.first.balance, 500);
    expect(forecast.days.last.balance, 460);
  });

  test('Umbuchung zwischen den gezeigten Konten ändert nichts', () {
    final entries = [
      _entry(DateTime(2026, 6, 2), 50, type: 'transfer', source: 't'),
      _entry(
        DateTime(2026, 6, 2),
        50,
        type: 'transfer',
        source: 't',
        income: true,
        account: 'spar',
      ),
    ];
    final orders = [_order(30, 5, kind: 'transfer', target: 'spar')];
    final both = run(
      balances: {'giro': 500, 'spar': 100},
      entries: entries,
      orders: orders,
    );
    expect(both.lowest.balance, 600);
    expect(both.months[1].expenses, 0);
    final target = run(
      balances: {'spar': 100},
      entries: entries,
      orders: orders,
    );
    expect(target.days.last.balance, 100 + 50 + 2 * 30);
    expect(run(entries: entries, orders: orders).days.last.balance, 390);
  });

  test('Alltagsausgaben: Median ohne Serien und Umbuchungen', () {
    final entries = [
      _entry(DateTime(2026, 2, 3), 300),
      _entry(DateTime(2026, 3, 3), 2000),
      _entry(DateTime(2026, 4, 3), 310),
      _entry(DateTime(2026, 4, 4), 700, series: 'miete'),
      _entry(DateTime(2026, 4, 5), 90, type: 'transfer', source: 't'),
      _entry(DateTime(2026, 5, 3), 5000),
    ];
    final usual = usualEverydaySpending(
      entries,
      accountIds: {'giro'},
      now: _now,
    );
    expect(usual, 310);
    final forecast = run(everyday: usual);
    expect(forecast.months[1].expenses, closeTo(310, 1e-9));
  });
}
