import 'dart:math' as math;

import 'allocation_card.dart';
import 'broker_import_dialog.dart';
import 'package:drift/drift.dart' show Value;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/account_balance_math.dart';
import 'package:wealthflow_core/finance/amount_input.dart';
import 'package:wealthflow_core/finance/currencies.dart';
import 'package:wealthflow_core/finance/dividend_math.dart' show roundCents;
import 'package:wealthflow_core/finance/dividend_projection.dart';
import 'package:wealthflow_core/finance/currency_conversion.dart';
import 'package:wealthflow_core/finance/exchange_rate_defaults.dart';
import 'package:wealthflow_core/finance/withholding_tax_defaults.dart';
import 'package:wealthflow_core/finance/portfolio_master_data.dart';
import 'package:wealthflow_core/finance/portfolio_tax_summary.dart';
import 'package:wealthflow_core/finance/sale_tax.dart';

import '../../app/app_theme.dart';
import '../../core/category_style.dart';
import '../../core/providers.dart';
import '../../core/widgets/bento.dart';
import '../../core/widgets/common_widgets.dart';
import '../../core/widgets/save_feedback.dart';

part 'investments/currency_dialogs.dart';
part 'investments/tax_allowance.dart';
part 'investments/physical_assets.dart';
part 'investments/positions.dart';
part 'investments/investment_editor.dart';
part 'investments/transactions.dart';

class InvestmentsPage extends ConsumerStatefulWidget {
  const InvestmentsPage({super.key});

  @override
  ConsumerState<InvestmentsPage> createState() => _InvestmentsPageState();
}

class _InvestmentsPageState extends ConsumerState<InvestmentsPage> {
  String _query = '';
  String _type = 'Alle';
  String _sort = 'Wert';
  String? _selectedAccountId;
  bool _searching = false;

  @override
  Widget build(BuildContext context) {
    ref.watch(currencyConverterProvider);
    final asyncItems = ref.watch(investmentsProvider);
    final accounts =
        ref.watch(accountsProvider).valueOrNull ?? const <Account>[];
    final entries =
        ref.watch(ledgerEntriesProvider).valueOrNull ?? const <LedgerEntry>[];
    final balanceHistories =
        ref.watch(accountBalanceHistoriesProvider).valueOrNull ??
        const <AccountBalanceHistory>[];
    final physicalAssets =
        ref.watch(physicalAssetsProvider).valueOrNull ??
        const <PhysicalAsset>[];
    final preference = ref.watch(preferencesProvider).valueOrNull;
    final purchases =
        ref.watch(investmentPurchasesProvider).valueOrNull ??
        const <InvestmentPurchase>[];
    final sales =
        ref.watch(portfolioSalesProvider).valueOrNull ??
        const <PortfolioSale>[];
    final receipts =
        ref.watch(dividendReceiptsProvider).valueOrNull ??
        const <DividendReceipt>[];
    final auditLogs =
        ref.watch(portfolioAuditLogsProvider).valueOrNull ??
        const <PortfolioAuditLog>[];
    final schedules =
        ref.watch(dividendSchedulesProvider).valueOrNull ??
        const <DividendSchedule>[];
    final configuredAssetTypes =
        ref.watch(assetClassesProvider).valueOrNull ??
        const <AssetClassesData>[];
    final assetTypeNames = configuredAssetTypes.isEmpty
        ? const [
            'Aktie',
            'ETF',
            'Kryptowährung',
            'Anleihe',
            'Fonds',
            'Hebelprodukt',
          ]
        : configuredAssetTypes.map((item) => item.name).toList();
    final eligibleAccounts = accounts.where((account) {
      if (account.usageType == 'portfolio') return true;
      if (account.usageType != 'unassigned') return false;
      return !entries.any((entry) => entry.accountId == account.id);
    }).toList();
    final eligibleIds = eligibleAccounts.map((account) => account.id).toSet();
    final selectedAccountId = eligibleIds.contains(_selectedAccountId)
        ? _selectedAccountId
        : eligibleIds.contains(preference?.selectedPortfolioAccountId)
        ? preference?.selectedPortfolioAccountId
        : eligibleAccounts.firstOrNull?.id;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1240),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Depot',
                titleSingleLine: true,
                action: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Portfolio durchsuchen',
                      isSelected: _searching,
                      onPressed: () => setState(() {
                        _searching = !_searching;
                        if (!_searching) _query = '';
                      }),
                      icon: const Icon(Icons.search_rounded),
                    ),
                    const SizedBox(width: 4),
                    FilledButton.icon(
                      onPressed: selectedAccountId == null
                          ? null
                          : () => _showAddPortfolioItem(
                              context,
                              ref,
                              accountId: selectedAccountId,
                            ),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Anlage'),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Weitere Aktionen',
                      icon: const Icon(Icons.more_vert_rounded),
                      onSelected: (value) => switch (value) {
                        'activity' => _showPortfolioActivity(
                          context,
                          ref: ref,
                          sales: sales,
                          auditLogs: auditLogs,
                        ),
                        'fee' when preference != null =>
                          _editDefaultInvestmentFee(context, ref, preference),
                        'rates' => _showExchangeRates(context, ref),
                        'allowance' when preference != null =>
                          _editTaxAllowance(
                            context,
                            ref,
                            preference,
                            ref
                                    .read(appConfigurationProvider)
                                    .valueOrNull
                                    ?.maximumTaxAllowance ??
                                1000,
                          ),
                        'converter' => _showCurrencyConverter(context, ref),
                        'import' when selectedAccountId != null =>
                          startBrokerImport(
                            context,
                            ref,
                            accountId: selectedAccountId,
                          ),
                        _ => Future<void>.value(),
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'import',
                          child: ListTile(
                            leading: Icon(Icons.upload_file_rounded),
                            title: Text('Trade Republic importieren (CSV)'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'activity',
                          child: ListTile(
                            leading: Icon(Icons.receipt_long_outlined),
                            title: Text('Verkäufe & Protokoll'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'allowance',
                          child: ListTile(
                            leading: Icon(Icons.savings_outlined),
                            title: Text('Freistellung bearbeiten'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'fee',
                          child: ListTile(
                            leading: Icon(Icons.request_quote_outlined),
                            title: Text('Standardgebühr'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'rates',
                          child: ListTile(
                            leading: Icon(Icons.currency_exchange_rounded),
                            title: Text('Wechselkurse'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'converter',
                          child: ListTile(
                            leading: Icon(Icons.calculate_outlined),
                            title: Text('Währungsrechner'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (eligibleAccounts.isNotEmpty)
                    FilterPill<String>(
                      label: 'Depot',
                      icon: Icons.account_balance_rounded,
                      value: selectedAccountId ?? eligibleAccounts.first.id,
                      options: {
                        for (final account in eligibleAccounts)
                          account.id: account.label,
                      },
                      onSelected: _selectPortfolioAccount,
                    ),
                  FilterPill<String>(
                    label: 'Klasse',
                    value: _type,
                    options: {
                      for (final value in <String>{
                        'Alle',
                        ...assetTypeNames,
                        'Wertgegenstände',
                      })
                        value: value,
                    },
                    onSelected: (value) => setState(() => _type = value),
                  ),
                  FilterPill<String>(
                    label: 'Sortieren',
                    value: _sort,
                    options: {
                      for (final value in const [
                        'Wert',
                        'Performance',
                        'Gewinn',
                        'Alphabetisch',
                        'Kaufdatum',
                      ])
                        value: value,
                    },
                    onSelected: (value) => setState(() => _sort = value),
                  ),
                  if (_searching)
                    SizedBox(
                      width: 280,
                      child: TextField(
                        autofocus: true,
                        onChanged: (value) =>
                            setState(() => _query = value.trim().toLowerCase()),
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: 'Name, Kürzel oder ISIN',
                          prefixIcon: Icon(Icons.search_rounded),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Expanded(
                child: asyncItems.when(
                  loading: () => const LoadingPlaceholder(),
                  error: (error, _) => LoadErrorMessage(
                    'Portfolio konnte nicht geladen werden',
                    error: error,
                  ),
                  data: (allItems) {
                    final portfolioItems = allItems
                        .where((item) => item.accountId == selectedAccountId)
                        .toList();
                    final accountAssets = physicalAssets
                        .where((item) => item.accountId == selectedAccountId)
                        .toList();
                    final items = portfolioItems.where((item) {
                      final matchesType =
                          _type == 'Alle' || item.assetType == _type;
                      final text =
                          '${item.name} ${item.symbol} ${item.isin} ${item.broker}'
                              .toLowerCase();
                      return matchesType && text.contains(_query);
                    }).toList();
                    final visibleAssets = accountAssets.where((asset) {
                      final matchesType =
                          _type == 'Alle' || _type == 'Wertgegenstände';
                      final text =
                          '${asset.name} ${asset.category} ${asset.metalType}'
                              .toLowerCase();
                      return matchesType && text.contains(_query);
                    }).toList();
                    items.sort(_compare);
                    if (selectedAccountId == null) {
                      return EmptyState(
                        icon: Icons.account_balance_outlined,
                        title: 'Portfolio-Konto erforderlich',
                        message:
                            'Lege zuerst ein leeres Konto an oder wähle ein noch ungenutztes Konto als Portfolio-Konto.',
                      );
                    }
                    if (portfolioItems.isEmpty && accountAssets.isEmpty) {
                      return EmptyState(
                        icon: Icons.candlestick_chart_rounded,
                        title: 'Dein Portfolio ist noch leer',
                        message:
                            'Erfasse eine Aktie, einen ETF oder eine andere Anlage. Wert und Performance werden automatisch berechnet.',
                        action: FilledButton.icon(
                          onPressed: () => _showAddPortfolioItem(
                            context,
                            ref,
                            accountId: selectedAccountId,
                          ),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Erste Anlage'),
                        ),
                      );
                    }
                    final securitiesValue = items.fold<double>(
                      0,
                      (sum, item) => sum + _value(item),
                    );
                    final physicalValue = visibleAssets.fold<double>(
                      0,
                      (sum, item) =>
                          sum + item.weightGrams * item.currentPricePerGram,
                    );
                    final selectedAccount = accounts
                        .where((account) => account.id == selectedAccountId)
                        .firstOrNull;
                    final cash = selectedAccount == null
                        ? 0.0
                        : accountBalanceAt(
                            account: selectedAccount,
                            date: DateTime.now(),
                            histories: balanceHistories,
                            entries: entries,
                            investments: allItems,
                            purchases: purchases,
                            sales: sales,
                            receipts: receipts,
                          );
                    final filterActive = _type != 'Alle' || _query.isNotEmpty;
                    final visibleCash = filterActive ? 0.0 : cash;
                    final portfolio =
                        securitiesValue + physicalValue + visibleCash;
                    final securitiesCost = items.fold<double>(
                      0,
                      (sum, item) => sum + _cost(item),
                    );
                    final unrealizedStockGain =
                        securitiesValue - securitiesCost;
                    final taxSummary = calculatePortfolioTaxYear(
                      year: DateTime.now().year,
                      allowance: preference?.taxAllowance ?? 1000,
                      investments: allItems,
                      schedules: schedules,
                      sales: sales,
                      purchases: purchases,
                      includePhysicalAssets:
                          preference?.includePhysicalAssetsInTaxAllowance ??
                          false,
                      converter: ref.watch(currencyConverterProvider),
                      through: DateTime.now(),
                    );
                    final taxEvents = calculatePortfolioTaxEvents(
                      year: DateTime.now().year,
                      allowance: preference?.taxAllowance ?? 1000,
                      investments: allItems,
                      schedules: schedules,
                      sales: sales,
                      purchases: purchases,
                      includePhysicalAssets:
                          preference?.includePhysicalAssetsInTaxAllowance ??
                          false,
                      converter: ref.watch(currencyConverterProvider),
                      through: DateTime.now(),
                    );
                    final converter = ref.watch(currencyConverterProvider);
                    final year = DateTime.now().year;
                    final yearlyDividends = buildDividendProjection(
                      portfolioItems
                          .where(
                            (item) =>
                                wasHeldDuringYear(item, purchases, sales, year),
                          )
                          .toList(),
                      schedules,
                      preference?.taxAllowance ?? 1000,
                      year,
                      purchases,
                      sales,
                      {
                        for (final account in accounts)
                          account.id: account.currency,
                      },
                      includePhysicalAssets:
                          preference?.includePhysicalAssetsInTaxAllowance ??
                          false,
                      converter: converter,
                    ).fold<double>(0, (sum, payment) => sum + payment.tax.net);
                    final allowance = taxSummary.allowance;
                    // The year's history only fits when there is one depot.
                    final history =
                        eligibleAccounts.length == 1 && !filterActive
                        ? (ref.watch(netWorthSnapshotsProvider).valueOrNull ??
                                  const <NetWorthSnapshot>[])
                              .where(
                                (row) => row.capturedAt.isAfter(
                                  DateTime.now().subtract(
                                    const Duration(days: 365),
                                  ),
                                ),
                              )
                              .toList()
                        : const <NetWorthSnapshot>[];
                    final positions = BentoCard(
                      title: 'Positionen · ${items.length}',
                      flush: true,
                      child: items.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.all(14),
                              child: Text('Keine Position passt zum Filter.'),
                            )
                          : Column(
                              children: [
                                for (final (index, item) in items.indexed) ...[
                                  if (index > 0)
                                    const Divider(height: 1, indent: 72),
                                  _InvestmentTile(
                                    item: item,
                                    share: securitiesValue <= 0
                                        ? 0
                                        : _value(item) / securitiesValue,
                                    purchaseCount: purchases
                                        .where(
                                          (row) => row.investmentId == item.id,
                                        )
                                        .length,
                                  ),
                                ],
                              ],
                            ),
                    );
                    const allocation = AllocationCard(
                      includeAccounts: false,
                      compact: true,
                    );
                    return ListView(
                      children: [
                        HeroWithStats(
                          hero: HeroTile(
                            label: 'Depotwert',
                            value: money(portfolio),
                            children: [
                              const SizedBox(height: 8),
                              Tooltip(
                                message:
                                    'Gewinn oder Verlust der gehaltenen Wertpapiere seit Kauf, ohne Verkäufe und Wertgegenstände.',
                                child: Row(
                                  children: [
                                    _HeroPill(
                                      '${signedMoney(unrealizedStockGain, income: unrealizedStockGain >= 0)}'
                                      '${securitiesCost == 0 ? '' : ' · ${_signedPercent(unrealizedStockGain / securitiesCost)}'}',
                                    ),
                                    const SizedBox(width: 8),
                                    const Flexible(
                                      child: HeroNote('seit Kauf'),
                                    ),
                                  ],
                                ),
                              ),
                              if (history.isNotEmpty) ...[
                                const SizedBox(height: 14),
                                const HeroNote('Wertpapiere im letzten Jahr'),
                                const SizedBox(height: 6),
                                SizedBox(
                                  height: 90,
                                  child: _DepotHistory(
                                    history: history,
                                    current: securitiesValue + physicalValue,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          stats: [
                            StatTile(
                              label: physicalValue > 0
                                  ? 'Wertpapiere & Sachwerte'
                                  : 'Wertpapiere',
                              value: money(securitiesValue + physicalValue),
                              sub:
                                  '${items.length} ${items.length == 1 ? 'Position' : 'Positionen'}',
                            ),
                            StatTile(
                              label: 'Cash im Depot',
                              value: money(visibleCash),
                              sub: portfolio <= 0
                                  ? null
                                  : '${_percentText(visibleCash / portfolio)} vom Depot',
                            ),
                            StatTile(
                              label: 'Dividenden $year',
                              value: money(yearlyDividends),
                              sub:
                                  '≈ ${money(yearlyDividends / 12)} pro Monat, netto',
                              tone: BentoTone.mint,
                            ),
                            StatTile(
                              label: 'Freistellung',
                              value:
                                  '${money(taxSummary.allowanceRemaining)} frei',
                              sub:
                                  '${money(taxSummary.allowanceUsed)} von ${money(allowance)} genutzt',
                              progress: allowance <= 0
                                  ? 0
                                  : taxSummary.allowanceUsed / allowance,
                              tone: BentoTone.peach,
                              onTap: () => _showTaxAllowanceInfo(
                                context,
                                taxSummary,
                                taxEvents,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        LayoutBuilder(
                          builder: (context, constraints) =>
                              constraints.maxWidth >= 900
                              ? Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(flex: 3, child: positions),
                                    const SizedBox(width: 14),
                                    const Expanded(child: allocation),
                                  ],
                                )
                              : Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    positions,
                                    const SizedBox(height: 12),
                                    allocation,
                                  ],
                                ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Wertgegenstände',
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            if (preference != null) ...[
                              const SizedBox(width: 8),
                              Text(
                                'Steuerlich einbeziehen',
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                              Switch.adaptive(
                                value: preference
                                    .includePhysicalAssetsInTaxAllowance,
                                onChanged: (value) => ref
                                    .read(databaseProvider)
                                    .savePreferences(
                                      preference
                                          .toCompanion(false)
                                          .copyWith(
                                            includePhysicalAssetsInTaxAllowance:
                                                Value(value),
                                            updatedAt: Value(
                                              DateTime.now().toUtc(),
                                            ),
                                          ),
                                    ),
                              ),
                            ],
                            IconButton(
                              tooltip: 'Wertgegenstand hinzufügen',
                              onPressed: () => _showPhysicalAssetEditor(
                                context,
                                ref,
                                accountId: selectedAccountId,
                              ),
                              icon: const Icon(Icons.add_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        if (visibleAssets.isEmpty)
                          const Text('Noch keine physischen Werte erfasst.')
                        else
                          for (final asset in visibleAssets) ...[
                            _PhysicalAssetTile(asset: asset),
                            const SizedBox(height: 10),
                          ],
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  int _compare(Investment a, Investment b) => switch (_sort) {
    'Performance' => _performance(b).compareTo(_performance(a)),
    'Gewinn' => (_value(b) - _cost(b)).compareTo(_value(a) - _cost(a)),
    'Alphabetisch' => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    'Kaufdatum' => b.purchaseDate.compareTo(a.purchaseDate),
    _ => _value(b).compareTo(_value(a)),
  };

  double _value(Investment item) =>
      ref.read(currencyConverterProvider).investmentValue(item);
  double _cost(Investment item) => ref
      .read(currencyConverterProvider)
      .toBase(
        item.quantity * item.purchasePrice + item.fees,
        item.instrumentCurrency.isEmpty
            ? moneyCurrency
            : item.instrumentCurrency,
      );
  double _performance(Investment item) =>
      _cost(item) == 0 ? 0 : (_value(item) - _cost(item)) / _cost(item);

  Future<void> _selectPortfolioAccount(String? accountId) async {
    if (accountId == null) return;
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    try {
      await ref
          .read(databaseProvider)
          .selectAccountForUsage(
            userId: userId,
            accountId: accountId,
            usageType: 'portfolio',
          );
      if (mounted) setState(() => _selectedAccountId = accountId);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Bad state: ', '')),
        ),
      );
    }
  }
}

String _signedPercent(double ratio) =>
    '${ratio >= 0 ? '+' : '−'}${(ratio.abs() * 100).toStringAsFixed(1).replaceAll('.', ',')} %';

String _percentText(double ratio) => '${(ratio * 100).round().clamp(0, 100)} %';

/// Translucent pill inside the petrol main tile.
class _HeroPill extends StatelessWidget {
  const _HeroPill(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .18),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: Colors.white,
      ),
    ),
  );
}

/// Depot value over the last year, from the saved net worth snapshots.
class _DepotHistory extends StatelessWidget {
  const _DepotHistory({required this.history, required this.current});

  final List<NetWorthSnapshot> history;

  /// Today's value of securities and physical assets, the line's end.
  final double current;

  @override
  Widget build(BuildContext context) {
    // Today's snapshot may predate the latest change: today's point is
    // always the current value.
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final rows = [
      for (final row in history)
        if (row.capturedAt.isBefore(today)) row,
    ]..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
    final spots = [
      for (final row in rows)
        FlSpot(
          row.capturedAt.millisecondsSinceEpoch.toDouble(),
          row.portfolioValue,
        ),
      FlSpot(now.millisecondsSinceEpoch.toDouble(), current),
    ];
    final low = spots.map((spot) => spot.y).reduce(math.min);
    final high = spots.map((spot) => spot.y).reduce(math.max);
    final pad = math.max((high - low) * .15, high * .01 + 1);
    const line = Colors.white;
    return ChartReveal(
      child: LineChart(
        LineChartData(
          minY: math.max(0, low - pad),
          maxY: high + pad,
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: const FlTitlesData(show: false),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipColor: (_) => chartTooltipColor(context),
              getTooltipItems: (spots) => [
                for (final spot in spots)
                  LineTooltipItem(
                    '${DateFormat('d. MMM', 'de_DE').format(DateTime.fromMillisecondsSinceEpoch(spot.x.toInt()))}\n${money(spot.y)}',
                    chartTooltipStyle(context),
                  ),
              ],
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              preventCurveOverShooting: true,
              color: line,
              barWidth: 2.5,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    line.withValues(alpha: .32),
                    line.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
