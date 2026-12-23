import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/amount_input.dart';
import 'package:wealthflow_core/finance/currencies.dart';
import 'package:wealthflow_core/finance/currency_conversion.dart';
import 'package:wealthflow_core/finance/dividend_math.dart';
import 'package:wealthflow_core/finance/dividend_projection.dart';
import 'package:wealthflow_core/finance/portfolio_tax_summary.dart';
import 'package:wealthflow_core/finance/sale_tax.dart';

import '../../app/app_theme.dart';
import '../../core/providers.dart';
import '../../core/category_style.dart';
import '../../core/widgets/bento.dart';
import '../../core/widgets/common_widgets.dart';
import '../../core/widgets/save_feedback.dart';
import 'dividend_prompt.dart';
import 'dividend_tax_breakdown.dart';
import 'investments_page.dart';
part 'dividends/payment_dialogs.dart';
part 'dividends/quick_entry.dart';

final _dividendInvestmentFilterProvider = StateProvider<String?>((_) => null);
const _allDividendInvestments = '__all__';
const _allDividendAccounts = '__all_accounts__';

class DividendsPage extends ConsumerStatefulWidget {
  const DividendsPage({super.key});

  @override
  ConsumerState<DividendsPage> createState() => _DividendsPageState();
}

class _DividendsPageState extends ConsumerState<DividendsPage> {
  int _selectedYear = DateTime.now().year;
  bool _projectTaxToYearEnd = false;
  String _selectedAccountId = _allDividendAccounts;

  @override
  Widget build(BuildContext context) {
    final investments = ref.watch(investmentsProvider);
    return investments.when(
      loading: () => const LoadingPlaceholder(),
      error: (error, _) => Center(
        child: Text('Dividenden konnten nicht geladen werden: $error'),
      ),
      data: (items) {
        final accounts =
            ref.watch(accountsProvider).valueOrNull ?? const <Account>[];
        final portfolioAccounts = accounts
            .where(
              (account) =>
                  account.usageType == 'portfolio' &&
                  items.any((item) => item.accountId == account.id),
            )
            .toList();
        final selectedAccountId =
            _selectedAccountId == _allDividendAccounts ||
                portfolioAccounts.any(
                  (account) => account.id == _selectedAccountId,
                )
            ? _selectedAccountId
            : _allDividendAccounts;
        final accountItems = selectedAccountId == _allDividendAccounts
            ? items
            : items
                  .where((item) => item.accountId == selectedAccountId)
                  .toList();
        final preference = ref.watch(preferencesProvider).valueOrNull;
        final selectedAccount = portfolioAccounts
            .where((account) => account.id == selectedAccountId)
            .firstOrNull;
        final baseCurrency =
            selectedAccount?.currency ?? preference?.currency ?? 'EUR';
        final taxAllowance = preference?.taxAllowance ?? 1000;
        final schedules =
            ref.watch(dividendSchedulesProvider).valueOrNull ??
            const <DividendSchedule>[];
        final sales =
            ref.watch(portfolioSalesProvider).valueOrNull ??
            const <PortfolioSale>[];
        final purchases =
            ref.watch(investmentPurchasesProvider).valueOrNull ??
            const <InvestmentPurchase>[];
        final taxThrough = _selectedYear == DateTime.now().year
            ? (_projectTaxToYearEnd
                  ? DateTime(_selectedYear, 12, 31, 23, 59, 59)
                  : DateTime.now())
            : DateTime(_selectedYear, 12, 31, 23, 59, 59);
        final taxYear = calculatePortfolioTaxYear(
          year: _selectedYear,
          allowance: taxAllowance,
          investments: accountItems,
          schedules: schedules,
          sales: sales,
          purchases: purchases,
          includePhysicalAssets:
              preference?.includePhysicalAssetsInTaxAllowance ?? false,
          converter: ref.watch(currencyConverterProvider),
          through: taxThrough,
        );
        var dividendItems = accountItems
            .where(
              (item) =>
                  wasHeldDuringYear(item, purchases, sales, _selectedYear) &&
                  (item.annualDividend > 0 ||
                      schedules.any((row) => row.investmentId == item.id)),
            )
            .toList()
            .toList();
        final fullProjection = buildDividendProjection(
          dividendItems,
          schedules,
          taxAllowance,
          _selectedYear,
          purchases,
          sales,
          {for (final account in accounts) account.id: account.currency},
          includePhysicalAssets:
              preference?.includePhysicalAssetsInTaxAllowance ?? false,
          converter: ref.watch(currencyConverterProvider),
        );
        dividendItems.sort(
          (a, b) => _netForInvestment(
            fullProjection,
            b.id,
          ).compareTo(_netForInvestment(fullProjection, a.id)),
        );
        final requestedSelection = ref.watch(_dividendInvestmentFilterProvider);
        final selectedId =
            requestedSelection == null ||
                requestedSelection == _allDividendInvestments
            ? _allDividendInvestments
            : dividendItems.any((item) => item.id == requestedSelection)
            ? requestedSelection
            : dividendItems.firstOrNull?.id;
        final visibleItems = selectedId == _allDividendInvestments
            ? dividendItems
            : dividendItems.where((item) => item.id == selectedId).toList();
        final projection = selectedId == _allDividendInvestments
            ? fullProjection
            : fullProjection
                  .where((payment) => payment.investment.id == selectedId)
                  .toList();
        final yearly = projection.fold<double>(
          0,
          (sum, payment) => sum + payment.tax.net,
        );
        final current = DateTime.now();
        final today = DateTime(current.year, current.month, current.day);
        // Payments from today on, across the turn of the year.
        List<ProjectedDividend> projectYear(int year) {
          final held = accountItems
              .where(
                (item) =>
                    wasHeldDuringYear(item, purchases, sales, year) &&
                    (item.annualDividend > 0 ||
                        schedules.any((row) => row.investmentId == item.id)) &&
                    (selectedId == _allDividendInvestments ||
                        item.id == selectedId),
              )
              .toList();
          if (year == _selectedYear) return projection;
          return buildDividendProjection(
            held,
            schedules,
            taxAllowance,
            year,
            purchases,
            sales,
            {for (final account in accounts) account.id: account.currency},
            includePhysicalAssets:
                preference?.includePhysicalAssetsInTaxAllowance ?? false,
            converter: ref.watch(currencyConverterProvider),
          );
        }

        final upcoming = [
          for (final year in [current.year, current.year + 1])
            ...projectYear(
              year,
            ).where((payment) => !payment.date.isBefore(today)),
        ]..sort((a, b) => a.date.compareTo(b.date));
        final past = [
          ...projection.where((payment) => payment.date.isBefore(today)),
        ]..sort((a, b) => b.date.compareTo(a.date));
        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PageHeader(
                    title: 'Dividenden',
                    titleSingleLine: true,
                    action: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (portfolioAccounts.length > 1)
                          FilterPill<String>(
                            label: 'Konto',
                            icon: Icons.account_balance_rounded,
                            value: selectedAccountId,
                            options: {
                              _allDividendAccounts: 'Alle',
                              for (final account in portfolioAccounts)
                                account.id: account.label,
                            },
                            onSelected: (value) => setState(() {
                              _selectedAccountId = value;
                              ref
                                      .read(
                                        _dividendInvestmentFilterProvider
                                            .notifier,
                                      )
                                      .state =
                                  _allDividendInvestments;
                            }),
                          ),
                        if (dividendItems.isNotEmpty)
                          FilterPill<String>(
                            label: 'Aktie',
                            value: selectedId ?? _allDividendInvestments,
                            options: {
                              _allDividendInvestments: 'Alle',
                              for (final item in dividendItems)
                                item.id: item.name,
                            },
                            onSelected: (value) =>
                                ref
                                        .read(
                                          _dividendInvestmentFilterProvider
                                              .notifier,
                                        )
                                        .state =
                                    value,
                          ),
                        PopupMenuButton<String>(
                          tooltip: 'Weitere Aktionen',
                          icon: const Icon(Icons.more_vert_rounded),
                          onSelected: (value) => switch (value) {
                            'auto' => setDividendAutoBook(
                              ref,
                              !(ref
                                      .read(dividendAutoBookProvider)
                                      .valueOrNull ??
                                  false),
                            ),
                            'yearEnd' => setState(
                              () =>
                                  _projectTaxToYearEnd = !_projectTaxToYearEnd,
                            ),
                            _ => openFinance(ref, 1),
                          },
                          itemBuilder: (_) => [
                            CheckedPopupMenuItem(
                              value: 'auto',
                              checked:
                                  ref
                                      .watch(dividendAutoBookProvider)
                                      .valueOrNull ??
                                  false,
                              child: const Text('Automatisch buchen'),
                            ),
                            if (_selectedYear == current.year)
                              CheckedPopupMenuItem(
                                value: 'yearEnd',
                                checked: _projectTaxToYearEnd,
                                child: const Text(
                                  'Freistellung bis Jahresende rechnen',
                                ),
                              ),
                            const PopupMenuItem(
                              value: 'positions',
                              child: ListTile(
                                leading: Icon(Icons.edit_rounded),
                                title: Text('Positionen verwalten'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (dividendItems.isEmpty) ...[
                    _YearSwitcher(
                      year: _selectedYear,
                      onChanged: (year) => setState(() => _selectedYear = year),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 360,
                      child: EmptyState(
                        icon: Icons.payments_rounded,
                        title: 'Noch keine Dividenden',
                        message:
                            'Hinterlege bei deinen Portfolio-Positionen die Dividende je Stück und Monat.',
                        action: FilledButton.icon(
                          onPressed: () => openFinance(ref, 1),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Position bearbeiten'),
                        ),
                      ),
                    ),
                  ] else ...[
                    _DividendOverview(
                      year: _selectedYear,
                      onYearChanged: (year) =>
                          setState(() => _selectedYear = year),
                      yearly: yearly,
                      projection: projection,
                      baseCurrency: baseCurrency,
                      taxYear: taxYear,
                      taxToYearEnd:
                          _projectTaxToYearEnd || _selectedYear != current.year,
                      upcoming: upcoming,
                      onNextTap: () => _showPaymentOverview(
                        context,
                        upcoming: upcoming,
                        past: past,
                        year: _selectedYear,
                        baseCurrency: baseCurrency,
                      ),
                      cost: visibleItems.fold<double>(
                        0,
                        (sum, item) =>
                            sum +
                            ref
                                .watch(currencyConverterProvider)
                                .toBase(
                                  item.quantity * item.purchasePrice +
                                      item.fees,
                                  item.instrumentCurrency.isEmpty
                                      ? baseCurrency
                                      : item.instrumentCurrency,
                                ),
                      ),
                      onTaxTap: () => _showDividendTaxInfo(
                        context,
                        taxYear,
                        projection,
                        sales,
                        _selectedYear,
                        taxThrough,
                      ),
                    ),
                    const SizedBox(height: 14),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final chart = BentoCard(
                          title: 'Monatlich · netto',
                          child: SizedBox(
                            height: constraints.maxWidth >= 900 ? 280 : 200,
                            child: _AnnualDividendChart(
                              investment: null,
                              projection: projection,
                              baseCurrency: baseCurrency,
                              goal: ref.watch(dividendGoalProvider).valueOrNull,
                              highlightMonth: _selectedYear == current.year
                                  ? current.month
                                  : null,
                            ),
                          ),
                        );
                        final companies = BentoCard(
                          title: 'Nach Unternehmen',
                          flush: true,
                          child: Column(
                            children: [
                              for (final (index, item)
                                  in visibleItems.indexed) ...[
                                if (index > 0)
                                  const Divider(height: 1, indent: 72),
                                _CompanyRow(
                                  item: item,
                                  annual: _annualDividend(projection, item.id),
                                  share: yearly <= 0
                                      ? 0
                                      : _annualDividend(projection, item.id) /
                                            yearly,
                                  baseCurrency: baseCurrency,
                                  subtitle:
                                      '${item.dividendFrequency} · '
                                      '${_perShareSummary(item, schedules)} je Stück',
                                ),
                              ],
                            ],
                          ),
                        );
                        if (constraints.maxWidth < 900) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              chart,
                              const SizedBox(height: 12),
                              companies,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 2, child: chart),
                            const SizedBox(width: 14),
                            Expanded(child: companies),
                          ],
                        );
                      },
                    ),
                  ],
                  if (dividendItems.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _DividendCalendar(
                      investments: dividendItems,
                      schedules: schedules,
                      projection: projection,
                      baseCurrency: baseCurrency,
                      selectedInvestmentId: selectedId,
                      year: _selectedYear,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CompactTaxMetric extends StatelessWidget {
  const _CompactTaxMetric({
    required this.label,
    required this.value,
    required this.icon,
  });
  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
      const SizedBox(width: 8),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.labelSmall),
          Text(
            value,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    ],
  );
}

String _paymentDay(ProjectedDividend payment) {
  final date = payment.paymentDateKnown
      ? DateFormat('d. MMM', 'de_DE').format(payment.date)
      : monthNames[payment.month - 1];
  return payment.date.year == DateTime.now().year
      ? date
      : '$date ${payment.date.year}';
}

/// All payments: upcoming ones first, then the past ones of [year].
Future<void> _showPaymentOverview(
  BuildContext context, {
  required List<ProjectedDividend> upcoming,
  required List<ProjectedDividend> past,
  required int year,
  required String baseCurrency,
}) {
  Widget section(String title, List<ProjectedDividend> rows, bool done) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
            child: Eyebrow(title),
          ),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Keine Zahlungen.'),
            ),
          for (final payment in rows)
            Builder(
              builder: (context) {
                final colors = WealthColors.of(context);
                return ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: Icon(
                    done ? Icons.check_circle_rounded : Icons.schedule_rounded,
                    color: done ? colors.income : colors.muted,
                  ),
                  title: Text(
                    payment.investment.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    payment.paymentDateKnown
                        ? _paymentDay(payment)
                        : '${_paymentDay(payment)} · Tag noch offen',
                  ),
                  trailing: Text(
                    money(payment.tax.net, currency: baseCurrency),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: done ? colors.income : null,
                    ),
                  ),
                );
              },
            ),
        ],
      );
  final soon = upcoming.take(24).toList();
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Dividendenzahlungen'),
      content: SizedBox(
        width: (MediaQuery.sizeOf(context).width - 64).clamp(280, 560),
        child: ListView(
          shrinkWrap: true,
          children: [
            section(
              soon.length < upcoming.length
                  ? 'Kommend · die nächsten ${soon.length}'
                  : 'Kommend',
              soon,
              false,
            ),
            section('Vergangen in $year', past, true),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Schließen'),
        ),
      ],
    ),
  );
}

Future<void> _showDividendTaxInfo(
  BuildContext context,
  PortfolioTaxSummary summary,
  List<ProjectedDividend> projection,
  List<PortfolioSale> sales,
  int year,
  DateTime through,
) async {
  var filter = 'Alle';
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) {
        final payments = projection.where((payment) {
          if (payment.date.isAfter(through)) return false;
          if (filter == 'Quellensteuer') return payment.tax.withholdingTax > 0;
          if (filter == 'Ländersteuer') {
            return payment.tax.germanCapitalTax +
                    payment.tax.solidaritySurcharge >
                0;
          }
          return true;
        }).toList();
        final yearSales = filter == 'Quellensteuer'
            ? const <PortfolioSale>[]
            : sales
                  .where(
                    (sale) =>
                        sale.soldAt.year == year &&
                        !sale.soldAt.isAfter(through),
                  )
                  .toList();
        return AlertDialog(
          title: Text('Steuern & Freistellung $year'),
          content: SizedBox(
            width: (MediaQuery.sizeOf(context).width - 64).clamp(300, 700),
            height: (MediaQuery.sizeOf(context).height - 220).clamp(320, 620),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 20,
                  runSpacing: 10,
                  children: [
                    _CompactTaxMetric(
                      label: 'Steuern gesamt',
                      value: money(summary.taxPaid),
                      icon: Icons.receipt_long_outlined,
                    ),
                    _CompactTaxMetric(
                      label: 'Freistellung verwendet',
                      value: money(summary.allowanceUsed),
                      icon: Icons.savings_outlined,
                    ),
                    _CompactTaxMetric(
                      label: 'Frei',
                      value: money(summary.allowanceRemaining),
                      icon: Icons.shield_outlined,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'Alle', label: Text('Alle')),
                    ButtonSegment(
                      value: 'Ländersteuer',
                      label: Text('Ländersteuer'),
                    ),
                    ButtonSegment(
                      value: 'Quellensteuer',
                      label: Text('Quellensteuer'),
                    ),
                  ],
                  selected: {filter},
                  onSelectionChanged: (value) =>
                      setDialogState(() => filter = value.first),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: payments.isEmpty && yearSales.isEmpty
                      ? const Center(
                          child: Text('Keine passenden Steuerereignisse.'),
                        )
                      : ListView(
                          children: [
                            for (final payment in payments)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const CircleAvatar(
                                  child: Icon(Icons.payments_outlined),
                                ),
                                title: Text(payment.investment.name),
                                subtitle: Text(
                                  '${DateFormat('dd.MM.yyyy').format(payment.date)} · '
                                  '${payment.investment.country.isEmpty ? 'Auslands' : payment.investment.country}-Quellensteuer '
                                  '${money(payment.tax.withholdingTax)} · '
                                  'Ländersteuer ${money(payment.tax.germanCapitalTax + payment.tax.solidaritySurcharge)}',
                                ),
                                trailing: Text(
                                  money(payment.tax.net),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            for (final sale in yearSales)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const CircleAvatar(
                                  child: Icon(Icons.sell_outlined),
                                ),
                                title: Text('${sale.assetName} · Verkauf'),
                                subtitle: Text(
                                  '${DateFormat('dd.MM.yyyy').format(sale.soldAt)} · '
                                  'Quellensteuer ${money(0)} · Ländersteuer ${money(sale.taxPaid)}',
                                ),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Schließen'),
            ),
          ],
        );
      },
    ),
  );
}

double _annualDividend(
  List<ProjectedDividend> projection,
  String investmentId,
) => _netForInvestment(projection, investmentId);

double _netForInvestment(
  List<ProjectedDividend> projection,
  String investmentId,
) => projection
    .where((payment) => payment.investment.id == investmentId)
    .fold<double>(0, (sum, payment) => sum + payment.tax.net);

String _perShareSummary(
  Investment investment,
  List<DividendSchedule> schedules,
) {
  final schedule = schedules
      .where((row) => row.investmentId == investment.id)
      .firstOrNull;
  final gross = schedule?.amountPerShare ?? investment.annualDividend;
  final currency = schedule?.currency ?? investment.dividendCurrency;
  return perShareMoney(gross, currency: currency);
}

class _DividendCalendar extends ConsumerWidget {
  const _DividendCalendar({
    required this.investments,
    required this.schedules,
    required this.projection,
    required this.baseCurrency,
    required this.selectedInvestmentId,
    required this.year,
  });

  final List<Investment> investments;
  final List<DividendSchedule> schedules;
  final List<ProjectedDividend> projection;
  final String baseCurrency;
  final String? selectedInvestmentId;
  final int year;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedId =
        selectedInvestmentId == null ||
            selectedInvestmentId == _allDividendInvestments
        ? _allDividendInvestments
        : investments.any((item) => item.id == selectedInvestmentId)
        ? selectedInvestmentId!
        : investments.first.id;
    final selected = selectedId == _allDividendInvestments
        ? null
        : investments.firstWhere((item) => item.id == selectedId);
    final exact = schedules
        .where(
          (row) =>
              row.investmentId == selectedId &&
              (row.paymentYear == year ||
                  (row.paymentYear == 0 && year == DateTime.now().year)),
        )
        .toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                'Kalender Januar bis Dezember',
                maxLines: 1,
                softWrap: false,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: selected == null
                      ? null
                      : () => _showQuickEntry(
                          context,
                          ref,
                          investment: selected,
                          schedules: exact,
                          baseCurrency: baseCurrency,
                          year: year,
                        ),
                  icon: const Icon(Icons.edit_calendar_rounded),
                  label: const Text('Schnellerfassung'),
                ),
                if (selected == null)
                  Text(
                    'Oben eine Aktie wählen, um ihre Termine zu erfassen.',
                    style: TextStyle(
                      fontSize: 12,
                      color: WealthColors.of(context).muted,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth < 560
                    ? constraints.maxWidth
                    : constraints.maxWidth < 950
                    ? (constraints.maxWidth - 12) / 2
                    : (constraints.maxWidth - 36) / 4;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (var month = 1; month <= 12; month++)
                      SizedBox(
                        width: width,
                        child: _DividendMonthCard(
                          month: month,
                          projection: projection,
                          baseCurrency: baseCurrency,
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            if (selected == null)
              const Text(
                'Für Bearbeitung und Schnellerfassung bitte eine einzelne Aktie auswählen.',
              )
            else if (exact.isNotEmpty)
              for (final row in exact)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    child: Text(
                      monthNames[row.paymentMonth - 1].substring(0, 3),
                    ),
                  ),
                  title: Text(
                    '${money(projection.where((payment) => payment.investment.id == selected.id && payment.month == row.paymentMonth).firstOrNull?.tax.net ?? 0, currency: baseCurrency)} netto',
                  ),
                  subtitle: Text(
                    [
                      row.exDate == null
                          ? 'Ex-Datum offen'
                          : 'Ex ${DateFormat('dd.MM.yyyy').format(row.exDate!)}',
                      row.paymentDate == null
                          ? 'Zahlungstermin offen'
                          : 'Zahlung ${DateFormat('dd.MM.yyyy').format(row.paymentDate!)}',
                      row.currency,
                    ].join(' · '),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Bearbeiten',
                        onPressed: () => _showScheduleEditor(
                          context,
                          ref,
                          investment: selected,
                          schedule: row,
                          baseCurrency: baseCurrency,
                        ),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      IconButton(
                        tooltip: 'Löschen',
                        onPressed: () => _deleteSchedule(context, ref, row),
                        icon: const Icon(Icons.delete_outline_rounded),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _AnnualDividendChart extends StatelessWidget {
  const _AnnualDividendChart({
    required this.investment,
    required this.projection,
    required this.baseCurrency,
    this.goal,
    this.highlightMonth,
  });

  final Investment? investment;
  final List<ProjectedDividend> projection;
  final String baseCurrency;

  /// Monthly goal, drawn as a dashed line.
  final double? goal;

  /// 1–12: this month's bar in full colour, the others lighter.
  final int? highlightMonth;

  @override
  Widget build(BuildContext context) {
    final values = List.generate(
      12,
      (index) => projection
          .where(
            (payment) =>
                (investment == null ||
                    payment.investment.id == investment!.id) &&
                payment.month == index + 1,
          )
          .fold<double>(0, (sum, payment) => sum + payment.tax.net),
    );
    final maximum = values.fold<double>(
      0,
      (max, value) => value > max ? value : max,
    );
    final top = math.max(maximum, goal ?? 0);
    final primary = Theme.of(context).colorScheme.primary;
    return ChartReveal(
      child: BarChart(
        BarChartData(
          maxY: top <= 0 ? 1 : top * 1.2,
          extraLinesData: ExtraLinesData(
            horizontalLines: [
              if (goal != null && goal! > 0)
                HorizontalLine(
                  y: goal!,
                  color: WealthColors.of(context).warning,
                  strokeWidth: 2,
                  dashArray: const [6, 5],
                  label: HorizontalLineLabel(
                    show: true,
                    alignment: Alignment.topLeft,
                    padding: const EdgeInsets.only(left: 4, bottom: 2),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: WealthColors.of(context).warning,
                    ),
                    labelResolver: (_) =>
                        'Ziel ${money(goal!, currency: baseCurrency)}',
                  ),
                ),
            ],
          ),
          borderData: FlBorderData(show: false),
          gridData: FlGridData(
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => FlLine(
              color: Theme.of(context).dividerColor.withValues(alpha: .2),
            ),
          ),
          titlesData: FlTitlesData(
            leftTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                getTitlesWidget: (value, meta) => Padding(
                  padding: const EdgeInsets.only(top: 6),
                  // Phones show "J F M …" so twelve labels fit side by side.
                  child: Text(
                    MediaQuery.sizeOf(context).width < 600
                        ? monthNames[value.toInt()].substring(0, 1)
                        : monthNames[value.toInt()].substring(0, 3),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
            ),
          ),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipColor: (_) => chartTooltipColor(context),
              getTooltipItem: (group, groupIndex, rod, rodIndex) => BarTooltipItem(
                '${monthNames[group.x]}\n${money(rod.toY, currency: baseCurrency)}',
                chartTooltipStyle(context),
              ),
            ),
          ),
          barGroups: [
            for (var index = 0; index < values.length; index++)
              BarChartGroupData(
                x: index,
                barRods: [
                  BarChartRodData(
                    toY: values[index],
                    width: 18,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(6),
                    ),
                    color: highlightMonth == null || highlightMonth == index + 1
                        ? primary
                        : primary.withValues(alpha: .4),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _DividendMonthCard extends StatelessWidget {
  const _DividendMonthCard({
    required this.month,
    required this.projection,
    required this.baseCurrency,
  });

  final int month;
  final List<ProjectedDividend> projection;
  final String baseCurrency;

  @override
  Widget build(BuildContext context) {
    final payments = projection
        .where((payment) => payment.month == month)
        .toList();
    final total = payments.fold<double>(
      0,
      (sum, payment) => sum + payment.tax.net,
    );
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: payments.isEmpty
            ? null
            : () => _showDividendPayments(
                context,
                title: monthNames[month - 1],
                payments: payments,
                baseCurrency: baseCurrency,
              ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                monthNames[month - 1],
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              Text(
                money(total, currency: baseCurrency),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: WealthColors.of(context).income,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              if (payments.isEmpty)
                Text(
                  'Keine Zahlung',
                  style: Theme.of(context).textTheme.bodySmall,
                )
              else
                for (final payment in payments)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${payment.investment.symbol.isEmpty ? payment.investment.name : payment.investment.symbol} · ${money(payment.tax.net, currency: baseCurrency)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          !payment.paymentDateKnown
                              ? '● Zahltag offen'
                              : payment.date.isAfter(DateTime.now())
                              ? '◷ Zukünftig'
                              : '✓ Eingegangen',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: !payment.paymentDateKnown
                                    ? WealthColors.of(context).expense
                                    : payment.date.isAfter(DateTime.now())
                                    ? Theme.of(context).colorScheme.primary
                                    : WealthColors.of(context).income,
                                fontWeight: FontWeight.w700,
                              ),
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

/// "‹ 2026 ›": switches the year shown.
class _YearSwitcher extends StatelessWidget {
  const _YearSwitcher({
    required this.year,
    required this.onChanged,
    this.onHero = false,
  });

  final int year;
  final ValueChanged<int> onChanged;
  final bool onHero;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now().year;
    final color = onHero ? Colors.white : null;
    final box = BoxDecoration(
      color: onHero
          ? Colors.white.withValues(alpha: .16)
          : Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(99),
      border: onHero
          ? null
          : Border.all(color: WealthColors.of(context).border),
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: DecoratedBox(
        decoration: box,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Vorheriges Jahr',
              color: color,
              onPressed: () => onChanged(year - 1),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            GestureDetector(
              onTap: year == now ? null : () => onChanged(now),
              child: Tooltip(
                message: year == now ? '' : 'Zum aktuellen Jahr',
                child: Text(
                  '$year',
                  style: TextStyle(fontWeight: FontWeight.w800, color: color),
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Nächstes Jahr',
              color: color,
              disabledColor: onHero ? Colors.white38 : null,
              onPressed: year >= now ? null : () => onChanged(year + 1),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

/// The year in tiles: total after tax and goal in the main tile, next
/// payment, yield, tax and allowance beside it.
class _DividendOverview extends StatelessWidget {
  const _DividendOverview({
    required this.year,
    required this.onYearChanged,
    required this.yearly,
    required this.projection,
    required this.baseCurrency,
    required this.taxYear,
    required this.taxToYearEnd,
    required this.cost,
    required this.onTaxTap,
    required this.upcoming,
    required this.onNextTap,
  });

  final int year;
  final ValueChanged<int> onYearChanged;
  final double yearly;
  final List<ProjectedDividend> projection;
  final String baseCurrency;
  final PortfolioTaxSummary taxYear;
  final bool taxToYearEnd;
  final double cost;
  final VoidCallback onTaxTap;

  /// Payments from today on, also next year's.
  final List<ProjectedDividend> upcoming;
  final VoidCallback onNextTap;

  @override
  Widget build(BuildContext context) {
    final next = upcoming.firstOrNull;
    final allowance = taxYear.allowance;
    return HeroWithStats(
      hero: HeroTile(
        label: 'Dividenden $year · netto',
        value: money(yearly, currency: baseCurrency),
        trailing: _YearSwitcher(
          year: year,
          onChanged: onYearChanged,
          onHero: true,
        ),
        children: [
          HeroNote(
            '≈ ${money(yearly / 12, currency: baseCurrency)} pro Monat · '
            '${money(taxYear.taxPaid)} Steuern',
          ),
          const SizedBox(height: 16),
          _DividendGoal(
            monthly: yearly / 12,
            currency: baseCurrency,
            onHero: true,
          ),
        ],
      ),
      stats: [
        StatTile(
          label: 'Nächste Zahlung',
          value: next == null
              ? '–'
              : money(next.tax.net, currency: baseCurrency),
          sub: next == null
              ? 'Keine geplant'
              : '${next.investment.name} · ${_paymentDay(next)}',
          tone: BentoTone.sky,
          onTap: onNextTap,
        ),
        StatTile(
          label: 'Rendite auf Einstand',
          value: cost <= 0
              ? '–'
              : '${(yearly / cost * 100).toStringAsFixed(1).replaceAll('.', ',')} %',
          sub: 'netto aufs eingesetzte Geld',
          tooltip: 'Dividenden nach Steuern geteilt durch den Kaufpreis.',
        ),
        StatTile(
          label: 'Steuern $year',
          value: money(taxYear.taxPaid),
          sub: taxToYearEnd ? 'bis Jahresende' : 'bis heute',
          onTap: onTaxTap,
        ),
        StatTile(
          label: 'Freistellung',
          value: '${money(taxYear.allowanceRemaining)} frei',
          sub:
              '${money(taxYear.allowanceUsed)} von ${money(allowance)} genutzt',
          progress: allowance <= 0 ? 0 : taxYear.allowanceUsed / allowance,
          tone: BentoTone.peach,
          onTap: onTaxTap,
        ),
      ],
    );
  }
}

/// One company in "Nach Unternehmen": yearly amount and its share.
class _CompanyRow extends ConsumerWidget {
  const _CompanyRow({
    required this.item,
    required this.annual,
    required this.share,
    required this.baseCurrency,
    required this.subtitle,
  });

  final Investment item;
  final double annual;
  final double share;
  final String baseCurrency;
  final String subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final symbol = item.symbol.isEmpty ? item.name : item.symbol;
    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      onTap: () => showInvestmentEditor(context, ref, investment: item),
      leading: IconTile(
        size: 40,
        background: CategoryStyle.color(context, item.name),
        foreground: Colors.white,
        label: symbol.substring(0, symbol.length.clamp(1, 4)).toUpperCase(),
      ),
      title: Text(
        item.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$subtitle · ${(share * 100).round()} %',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          ShareBar(share: share),
        ],
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            money(annual, currency: baseCurrency),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          Text(
            '${money(annual / 12, currency: baseCurrency)}/Monat',
            style: TextStyle(
              fontSize: 12,
              color: WealthColors.of(context).muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// "13,56 € von 100 € im Monat": progress towards the user's dividend goal.
class _DividendGoal extends ConsumerWidget {
  const _DividendGoal({
    required this.monthly,
    required this.currency,
    this.onHero = false,
  });

  final double monthly;
  final String currency;

  /// White on the petrol main tile.
  final bool onHero;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = WealthColors.of(context);
    final accent = onHero ? Colors.white : colors.income;
    final goal = ref.watch(dividendGoalProvider).valueOrNull;
    if (goal == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            foregroundColor: onHero ? Colors.white : null,
          ),
          onPressed: () => _editGoal(context, ref, null),
          icon: const Icon(Icons.flag_outlined, size: 18),
          label: const Text('Monatsziel für Dividenden festlegen'),
        ),
      );
    }
    final progress = (monthly / goal).clamp(0.0, 1.0);
    final reached = monthly >= goal;
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusControl),
      onTap: () => _editGoal(context, ref, goal),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  reached ? Icons.emoji_events_outlined : Icons.flag_outlined,
                  size: 18,
                  color: accent,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    reached
                        ? 'Ziel erreicht: ${money(monthly, currency: currency)} '
                              'von ${money(goal, currency: currency)} im Monat'
                        : '${money(monthly, currency: currency)} von '
                              '${money(goal, currency: currency)} im Monat · '
                              'noch ${money(goal - monthly, currency: currency)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                Text(
                  '${(monthly / goal * 100).round()} %',
                  style: TextStyle(fontWeight: FontWeight.w700, color: accent),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                color: accent,
                backgroundColor: onHero
                    ? Colors.white.withValues(alpha: .2)
                    : colors.incomeSoft,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editGoal(
    BuildContext context,
    WidgetRef ref,
    double? current,
  ) async {
    final controller = TextEditingController(
      text: current == null ? '' : formatAmountInput(current),
    );
    final result = await showDialog<double>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Monatsziel für Dividenden'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Nach Steuern pro Monat',
            suffixText: currency,
            helperText:
                'Zum Beispiel 100 – der Fortschritt steht im Überblick.',
          ),
          onSubmitted: (value) =>
              Navigator.pop(dialogContext, parseAmount(value)),
        ),
        actions: [
          if (current != null)
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 0.0),
              child: const Text('Ziel entfernen'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, parseAmount(controller.text)),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    disposeAfterClose(controller);
    if (result != null) await setDividendGoal(ref, result);
  }
}
