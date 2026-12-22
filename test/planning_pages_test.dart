import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wealthflow/app/app_theme.dart';
import 'package:wealthflow/core/providers.dart';
import 'package:wealthflow/features/finance/reconcile_dialog.dart';
import 'package:wealthflow/features/household/cashflow_page.dart';
import 'package:wealthflow/features/household/savings_goals_page.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/currency_conversion.dart';

final _now = DateTime.now();

Account _account(String id, String label, double balance) => Account(
  id: id,
  userId: 'u',
  bankName: 'Bank',
  label: label,
  holder: '',
  iban: '',
  bic: '',
  accountNumber: '',
  currency: 'EUR',
  balance: balance,
  availableBalance: balance,
  usageType: 'household',
  notes: '',
  displayOrder: 0,
  createdAt: _now,
  updatedAt: _now,
);

StandingOrder _order(
  String id,
  double amount,
  int day, {
  String kind = 'expense',
  String target = '',
}) => StandingOrder(
  id: id,
  userId: 'u',
  accountId: 'giro',
  targetAccountId: target,
  kind: kind,
  amount: amount,
  category: '',
  merchant: id,
  description: '',
  paymentMethod: '',
  interval: 'monthly',
  dayOfMonth: day,
  startDate: DateTime(_now.year - 1),
  createdAt: _now,
  updatedAt: _now,
);

SavingsGoal _goal(
  String name,
  double target, {
  double saved = 0,
  String account = '',
  DateTime? date,
}) => SavingsGoal(
  id: name,
  userId: 'u',
  name: name,
  targetAmount: target,
  savedAmount: saved,
  accountId: account,
  targetDate: date,
  createdAt: _now,
  updatedAt: _now,
);

void main() {
  Future<void> pump(WidgetTester tester, Widget page, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(database),
          currentUserIdProvider.overrideWithValue('u'),
          currencyConverterProvider.overrideWithValue(
            CurrencyConverter('EUR', const {}),
          ),
          accountsProvider.overrideWith(
            (_) => Stream.value([
              _account('giro', 'Girokonto', 640),
              _account('spar', 'Tagesgeld', 2400),
            ]),
          ),
          accountBalanceHistoriesProvider.overrideWith(
            (_) => Stream.value(const <AccountBalanceHistory>[]),
          ),
          ledgerEntriesProvider.overrideWith(
            (_) => Stream.value(const <LedgerEntry>[]),
          ),
          allInvestmentsProvider.overrideWith(
            (_) => Stream.value(const <Investment>[]),
          ),
          investmentPurchasesProvider.overrideWith(
            (_) => Stream.value(const <InvestmentPurchase>[]),
          ),
          portfolioSalesProvider.overrideWith(
            (_) => Stream.value(const <PortfolioSale>[]),
          ),
          dividendReceiptsProvider.overrideWith(
            (_) => Stream.value(const <DividendReceipt>[]),
          ),
          physicalAssetsProvider.overrideWith(
            (_) => Stream.value(const <PhysicalAsset>[]),
          ),
          standingOrdersProvider.overrideWith(
            (_) => Stream.value([
              _order('Miete', 980, 1),
              _order('Gehalt', 1450, 28, kind: 'income'),
              _order('Sparen', 200, 2, kind: 'saving', target: 'spar'),
            ]),
          ),
          savingsGoalsProvider.overrideWith(
            (_) => Stream.value([
              _goal(
                'Urlaub in Norwegen',
                6000,
                account: 'spar',
                date: DateTime(_now.year + 1, _now.month, _now.day),
              ),
              _goal('Notgroschen', 5000, saved: 5000),
              _goal('Neues Fahrrad', 1800, saved: 450),
            ]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: page),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final size in [const Size(360, 800), const Size(1280, 900)]) {
    testWidgets('Cashflow-Vorschau passt auf $size', (tester) async {
      await pump(tester, const CashflowPage(), size);
      expect(find.textContaining('Tiefster Stand'), findsOneWidget);
      await tester.tap(find.text('12 Monate'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // SHOT cashflow
    });

    testWidgets('Sparziele passen auf $size', (tester) async {
      await pump(tester, const SavingsGoalsPage(), size);
      expect(find.text('Ziel erreicht'), findsOneWidget);
      expect(find.textContaining('per Dauerauftrag kommen'), findsOneWidget);
      // SHOT ziele
      await tester.tap(find.text('Neues Fahrrad'));
      await tester.pumpAndSettle();
      expect(find.text('Sparziel ändern'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // SHOT editor
    });
  }

  testWidgets('Kontoabgleich zeigt die Differenz', (tester) async {
    await pump(
      tester,
      Consumer(
        builder: (context, ref, _) => TextButton(
          onPressed: () => showReconcileDialog(
            context,
            ref,
            account: _account('giro', 'Girokonto', 640),
            current: 640,
          ),
          child: const Text('öffnen'),
        ),
      ),
      const Size(360, 800),
    );
    await tester.tap(find.text('öffnen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '600,50');
    await tester.pump();
    expect(find.textContaining('Differenz: -39,50'), findsOneWidget);
    expect(find.text('Differenz als Buchung erfassen'), findsOneWidget);
    // SHOT abgleich
    await tester.enterText(find.byType(TextField), '640');
    await tester.pump();
    expect(find.text('Beide Stände stimmen überein.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
