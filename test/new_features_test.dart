import 'package:flutter_test/flutter_test.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/allowance_harvest.dart';
import 'package:wealthflow_core/finance/currency_conversion.dart';
import 'package:wealthflow_core/finance/month_review.dart';
import 'package:wealthflow_core/finance/subscriptions.dart';

LedgerEntry _entry(
  String merchant,
  DateTime date,
  double amount, {
  bool income = false,
  String category = 'Abos',
}) => LedgerEntry(
  id: '$merchant-$date',
  userId: 'u',
  bookingDate: date,
  amount: amount,
  isIncome: income,
  category: category,
  merchant: merchant,
  description: '',
  paymentMethod: '',
  recurrenceId: '',
  sourceType: '',
  sourceId: '',
  vehicleId: '',
  accountId: 'giro',
  accountApplied: true,
  createdAt: date,
  updatedAt: date,
);

Investment _position(
  String name, {
  String type = 'Aktie',
  double price = 100,
  double bought = 80,
  double quantity = 10,
}) => Investment(
  id: name,
  userId: 'u',
  accountId: 'depot',
  name: name,
  symbol: '',
  isin: '',
  wkn: '',
  assetType: type,
  instrumentSubtype: '',
  positionDirection: '',
  issuer: '',
  underlying: '',
  instrumentCurrency: 'EUR',
  nominalValue: 0,
  couponRate: 0,
  strikePrice: 0,
  knockOutBarrier: 0,
  leverage: 0,
  subscriptionRatio: 0,
  broker: '',
  country: '',
  sector: '',
  purchaseDate: DateTime(2025),
  purchasePrice: bought,
  quantity: quantity,
  fees: 0,
  currentPrice: price,
  annualDividend: 0,
  dividendCurrency: 'EUR',
  dividendExchangeRate: 1,
  dividendWithholdingTaxRate: 0,
  dividendFrequency: 'jährlich',
  dividendStartMonth: 1,
  notes: '',
  createdAt: DateTime(2025),
  updatedAt: DateTime(2025),
);

void main() {
  final today = DateTime(2026, 12, 10);

  group('Abo-Radar', () {
    test('finds monthly subscriptions and a price increase', () {
      final entries = [
        for (var m = 5; m <= 12; m++)
          _entry('Netflix', DateTime(2026, m, 3), m >= 10 ? 15.99 : 13.99),
        for (var m = 1; m <= 12; m++)
          _entry('Rewe', DateTime(2026, m, 5), 40.0 + m * 7),
        for (var m = 1; m <= 12; m++)
          _entry('Rewe', DateTime(2026, m, 19), 30.0),
        _entry('Haftpflicht', DateTime(2025, 12, 1), 64.0),
        _entry('Haftpflicht', DateTime(2026, 12, 1), 64.0),
        // Ended in summer: no longer running.
        for (var m = 1; m <= 6; m++) _entry('Gym', DateTime(2026, m, 1), 30.0),
      ];
      final found = detectSubscriptions(entries, today: today);
      expect(found.map((s) => s.merchant), ['Netflix', 'Haftpflicht']);
      final netflix = found.first;
      expect(netflix.rhythm, 'monatlich');
      expect(netflix.amount, 15.99);
      expect(netflix.priceChange, closeTo(2, 1e-9));
      expect(netflix.changedOn, DateTime(2026, 10, 3));
      expect(netflix.yearly, closeTo(191.88, 1e-9));
      expect(found.last.rhythm, 'jährlich');
    });
  });

  test('Monatsrückblick sums the month and compares the savings rate', () {
    final review = reviewMonth([
      _entry('Arbeit', DateTime(2026, 11, 1), 3000, income: true),
      _entry('Miete', DateTime(2026, 11, 2), 900, category: 'Wohnen'),
      _entry('Rewe', DateTime(2026, 11, 9), 300, category: 'Lebensmittel'),
      _entry('Arbeit', DateTime(2026, 10, 1), 3000, income: true),
      _entry('Miete', DateTime(2026, 10, 2), 2400, category: 'Wohnen'),
    ], DateTime(2026, 11));
    expect(review.income, 3000);
    expect(review.expenses, 1200);
    expect(review.savingsRate, closeTo(.6, 1e-9));
    expect(review.previousSavingsRate, closeTo(.2, 1e-9));
    expect(review.topCategories.first.category, 'Wohnen');
  });

  test('Freibetrag: shares that realize the remaining allowance', () {
    final converter = CurrencyConverter('EUR', const {});
    final candidates = allowanceHarvest(
      [
        _position('Aktie A'),
        // Equity ETF: only 70 % of the gain is taxable.
        _position('MSCI World', type: 'ETF', price: 110, bought: 100),
        _position('Verlierer', price: 50),
        _position('Bitcoin', type: 'Kryptowährung'),
      ],
      100,
      converter,
    );
    expect(candidates.map((c) => c.investment.name), [
      'Aktie A',
      'MSCI World',
    ]);
    // 20 € gain per share: 5 shares use 100 € allowance.
    expect(candidates.first.shares, closeTo(5, 1e-9));
    expect(candidates.first.taxableGain, closeTo(100, 1e-9));
    // 7 € taxable per share, capped at the 10 shares held.
    expect(candidates.last.shares, 10);
    expect(candidates.last.taxableGain, closeTo(70, 1e-9));
  });
}
