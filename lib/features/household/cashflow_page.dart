import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/account_balance_math.dart';
import 'package:wealthflow_core/finance/cashflow_forecast.dart';

import '../../app/app_theme.dart';
import '../../core/providers.dart';
import '../../core/widgets/common_widgets.dart';

/// Household accounts with their current balance in the base currency.
final householdBalancesProvider =
    Provider<List<({Account account, double balance})>>((ref) {
      final investments =
          ref.watch(allInvestmentsProvider).valueOrNull ?? const <Investment>[];
      final converter = ref.watch(currencyConverterProvider);
      final accounts = householdAccounts(
        ref.watch(accountsProvider).valueOrNull ?? const <Account>[],
        investments: investments,
        physicalAssets:
            ref.watch(physicalAssetsProvider).valueOrNull ??
            const <PhysicalAsset>[],
      );
      return [
        for (final account in accounts)
          (
            account: account,
            balance: converter.toBase(
              accountBalanceAt(
                account: account,
                date: DateTime.now(),
                histories:
                    ref.watch(accountBalanceHistoriesProvider).valueOrNull ??
                    const <AccountBalanceHistory>[],
                entries:
                    ref.watch(ledgerEntriesProvider).valueOrNull ??
                    const <LedgerEntry>[],
                investments: investments,
                purchases:
                    ref.watch(investmentPurchasesProvider).valueOrNull ??
                    const <InvestmentPurchase>[],
                sales:
                    ref.watch(portfolioSalesProvider).valueOrNull ??
                    const <PortfolioSale>[],
                receipts:
                    ref.watch(dividendReceiptsProvider).valueOrNull ??
                    const <DividendReceipt>[],
              ),
              account.currency,
            ),
          ),
      ];
    });

/// Household accounts that fall below zero within 60 days through bookings
/// already known; without the estimate of everyday spending.
final accountsRunningLowProvider =
    Provider<List<({Account account, CashflowDay day})>>((ref) {
      final now = DateTime.now();
      final converter = ref.watch(currencyConverterProvider);
      final entries =
          ref.watch(ledgerEntriesProvider).valueOrNull ?? const <LedgerEntry>[];
      final orders =
          ref.watch(standingOrdersProvider).valueOrNull ??
          const <StandingOrder>[];
      final result = <({Account account, CashflowDay day})>[];
      for (final item in ref.watch(householdBalancesProvider)) {
        if (item.balance < 0) continue;
        final day = forecastCashflow(
          balances: {item.account.id: item.balance},
          entries: entries,
          orders: orders,
          now: now,
          through: DateTime(now.year, now.month, now.day + 60),
          toBase: (amount, _) =>
              converter.toBase(amount, item.account.currency),
        ).firstNegative;
        if (day != null) result.add((account: item.account, day: day));
      }
      return result;
    });

/// Cashflow-Vorschau: how the balance develops over the next months.
class CashflowPage extends ConsumerStatefulWidget {
  const CashflowPage({super.key});

  @override
  ConsumerState<CashflowPage> createState() => _CashflowPageState();
}

class _CashflowPageState extends ConsumerState<CashflowPage> {
  /// Empty for all household accounts.
  var _accountId = '';
  var _months = 3;
  var _everyday = true;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    final all = ref.watch(householdBalancesProvider);
    if (ref.watch(accountsProvider).hasValue && all.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(title: 'Cashflow-Vorschau'),
            Expanded(
              child: EmptyState(
                icon: Icons.show_chart_rounded,
                title: 'Noch kein Haushaltskonto',
                message:
                    'Lege ein Konto an und erfasse Daueraufträge wie Gehalt '
                    'und Miete. Dann siehst du hier, wie sich dein '
                    'Kontostand entwickelt.',
              ),
            ),
          ],
        ),
      );
    }
    final chosen = all.where((item) => item.account.id == _accountId).toList();
    final shown = chosen.isEmpty ? all : chosen;
    final converter = ref.watch(currencyConverterProvider);
    final currencies = {
      for (final item in all) item.account.id: item.account.currency,
    };
    double toBase(double amount, String id) =>
        converter.toBase(amount, currencies[id] ?? converter.baseCurrency);
    final entries =
        ref.watch(ledgerEntriesProvider).valueOrNull ?? const <LedgerEntry>[];
    final now = DateTime.now();
    final usual = usualEverydaySpending(
      entries,
      accountIds: shown.map((item) => item.account.id).toSet(),
      now: now,
      toBase: toBase,
    );
    final forecast = forecastCashflow(
      balances: {for (final item in shown) item.account.id: item.balance},
      entries: entries,
      orders:
          ref.watch(standingOrdersProvider).valueOrNull ??
          const <StandingOrder>[],
      now: now,
      // Full months, so the last row can be compared with the others.
      through: DateTime(now.year, now.month + _months + 1, 0),
      everydayPerMonth: _everyday ? usual : 0,
      toBase: toBase,
    );
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(title: 'Cashflow-Vorschau'),
              Expanded(
                child: ListView(
                  // Room for the floating label of the first field.
                  padding: const EdgeInsets.only(top: 8),
                  children: [
                    if (all.length > 1) ...[
                      DropdownButtonFormField<String>(
                        initialValue: chosen.isEmpty ? '' : _accountId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Konto'),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('Alle Haushaltskonten'),
                          ),
                          for (final item in all)
                            DropdownMenuItem(
                              value: item.account.id,
                              child: Text(
                                item.account.label,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) =>
                            setState(() => _accountId = value ?? ''),
                      ),
                      const SizedBox(height: 12),
                    ],
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 3, label: Text('3 Monate')),
                        ButtonSegment(value: 6, label: Text('6 Monate')),
                        ButtonSegment(value: 12, label: Text('12 Monate')),
                      ],
                      selected: {_months},
                      showSelectedIcon: false,
                      onSelectionChanged: (value) =>
                          setState(() => _months = value.single),
                    ),
                    const SizedBox(height: 12),
                    _Outlook(forecast: forecast),
                    const SizedBox(height: 12),
                    Card(
                      child: SwitchListTile(
                        value: _everyday && usual > 0,
                        onChanged: usual > 0
                            ? (value) => setState(() => _everyday = value)
                            : null,
                        title: const Text('Alltagsausgaben einrechnen'),
                        subtitle: Text(
                          usual > 0
                              ? 'Geschätzt ${money(usual)} im Monat, aus den '
                                    'letzten drei Monaten ohne Daueraufträge '
                                    'und Serien.'
                              : 'Dafür fehlen noch Ausgaben aus '
                                    'abgeschlossenen Monaten.',
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          children: [
                            for (final month in forecast.months)
                              _MonthRow(month: month),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Eingerechnet sind Daueraufträge und Buchungen mit '
                      'Datum in der Zukunft. Dividenden sind nicht enthalten.',
                      style: TextStyle(fontSize: 12, color: colors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// With the year, since the forecast reaches into the next one.
String _date(DateTime date) => DateFormat('dd.MM.yyyy').format(date);

class _Outlook extends StatelessWidget {
  const _Outlook({required this.forecast});

  final CashflowForecast forecast;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    final negative = forecast.firstNegative;
    final lowest = forecast.lowest;
    final line = negative == null
        ? Theme.of(context).colorScheme.primary
        : colors.expense;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              negative == null
                  ? 'Voraussichtlich kein Minus'
                  : negative.date == forecast.days.first.date
                  ? 'Das Konto ist schon im Minus'
                  : 'Voraussichtlich im Minus ab ${_date(negative.date)}',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: negative == null ? null : colors.expense,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Tiefster Stand ${money(lowest.balance)} am '
              '${_date(lowest.date)}',
              style: TextStyle(color: colors.muted),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 180,
              child: ChartReveal(
                child: LineChart(
                  LineChartData(
                    borderData: FlBorderData(show: false),
                    gridData: const FlGridData(show: false),
                    titlesData: const FlTitlesData(show: false),
                    extraLinesData: ExtraLinesData(
                      horizontalLines: [
                        if (lowest.balance < 0)
                          HorizontalLine(
                            y: 0,
                            color: colors.muted,
                            strokeWidth: 1,
                            dashArray: const [4, 4],
                          ),
                      ],
                    ),
                    lineTouchData: LineTouchData(
                      touchTooltipData: LineTouchTooltipData(
                        getTooltipColor: (_) => chartTooltipColor(context),
                        fitInsideHorizontally: true,
                        fitInsideVertically: true,
                        getTooltipItems: (spots) => [
                          for (final spot in spots)
                            LineTooltipItem(
                              '${shortDate(forecast.days[spot.x.round()].date)}\n'
                              '${money(spot.y)}',
                              chartTooltipStyle(context),
                            ),
                        ],
                      ),
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        spots: [
                          for (final (index, day) in forecast.days.indexed)
                            FlSpot(index.toDouble(), day.balance),
                        ],
                        barWidth: 2.5,
                        color: line,
                        isCurved: true,
                        preventCurveOverShooting: true,
                        dotData: const FlDotData(show: false),
                        belowBarData: BarAreaData(
                          show: true,
                          gradient: chartAreaGradient(line),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    'Heute ${money(forecast.days.first.balance)}',
                    style: TextStyle(fontSize: 12, color: colors.muted),
                  ),
                ),
                Text(
                  _date(forecast.days.last.date),
                  style: TextStyle(fontSize: 12, color: colors.muted),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthRow extends StatelessWidget {
  const _MonthRow({required this.month});

  final CashflowMonth month;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    return ListTile(
      title: Text(monthLabel(month.month)),
      subtitle: Text(
        '${signedMoney(month.income, income: true)} · '
        '${signedMoney(month.expenses, income: false)}',
        style: TextStyle(color: colors.muted),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            money(month.endBalance),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: month.endBalance < 0 ? colors.expense : null,
            ),
          ),
          Text(
            'am Monatsende',
            style: TextStyle(fontSize: 11, color: colors.muted),
          ),
        ],
      ),
    );
  }
}
