import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/account_balance_math.dart';
import 'package:wealthflow_core/finance/budget_period.dart';
import 'package:wealthflow_core/finance/category_budget.dart';
import 'package:wealthflow_core/finance/allowance_harvest.dart';
import 'package:wealthflow_core/finance/dividend_projection.dart';
import 'package:wealthflow_core/finance/month_review.dart';
import 'package:wealthflow_core/finance/free_to_spend.dart';
import 'package:wealthflow_core/finance/goals_and_alerts.dart';
import 'package:wealthflow_core/finance/portfolio_tax_summary.dart';

import '../../app/app_lifecycle_guard.dart';
import '../../app/app_theme.dart';
import '../../app/app_shell.dart' show desktopBreakpoint;
import '../../core/providers.dart';
import '../../core/security/device_security.dart';
import '../finance/allocation_card.dart';
import 'cockpit.dart';
import 'insight_cards.dart';
import '../finance/dividend_prompt.dart';
import '../household/cashflow_page.dart';
import '../household/standing_orders_page.dart';
import '../household/subscriptions_page.dart';
import '../search/search_page.dart';
import '../../core/widgets/common_widgets.dart';
import '../../core/widgets/design_switcher.dart';
part 'dashboard_cards.dart';
part 'dashboard_charts.dart';

class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage> {
  final _seenAlerts = <String>{};
  Set<String> _hiddenTiles = {};
  static const _defaultCardOrder = [
    'portfolio',
    'dividends',
    'cashflow',
    'vehicles',
  ];
  late DateTime _selectedMonth = DateTime(
    DateTime.now().year,
    DateTime.now().month,
  );
  String _sortMode = 'default';
  List<String> _customOrder = [..._defaultCardOrder];
  String? _loadedForUser;

  @override
  Widget build(BuildContext context) {
    final accounts =
        ref.watch(accountsProvider).valueOrNull ?? const <Account>[];
    final investments =
        ref.watch(allInvestmentsProvider).valueOrNull ?? const <Investment>[];
    final physicalAssets =
        ref.watch(allPhysicalAssetsProvider).valueOrNull ??
        const <PhysicalAsset>[];
    final vehicles =
        ref.watch(vehiclesProvider).valueOrNull ?? const <Vehicle>[];
    final schedules =
        ref.watch(dividendSchedulesProvider).valueOrNull ??
        const <DividendSchedule>[];
    final entries =
        ref.watch(ledgerEntriesProvider).valueOrNull ?? const <LedgerEntry>[];
    final balanceHistories =
        ref.watch(accountBalanceHistoriesProvider).valueOrNull ??
        const <AccountBalanceHistory>[];
    final snapshots =
        ref.watch(netWorthSnapshotsProvider).valueOrNull ??
        const <NetWorthSnapshot>[];
    final purchases =
        ref.watch(investmentPurchasesProvider).valueOrNull ??
        const <InvestmentPurchase>[];
    final sales =
        ref.watch(portfolioSalesProvider).valueOrNull ??
        const <PortfolioSale>[];
    final allReceipts =
        ref.watch(dividendReceiptsProvider).valueOrNull ??
        const <DividendReceipt>[];
    final standingOrders =
        ref.watch(standingOrdersProvider).valueOrNull ??
        const <StandingOrder>[];
    final budgets =
        ref.watch(categoryBudgetsProvider).valueOrNull ??
        const <CategoryBudget>[];
    final userId = ref.watch(currentUserIdProvider);
    if (userId != null && _loadedForUser != userId) {
      _loadedForUser = userId;
      Future<void>.microtask(() => _loadCardLayout(userId));
    }
    final user = ref.watch(authControllerProvider).user;
    final monthEnd = DateTime(
      _selectedMonth.year,
      _selectedMonth.month + 1,
    ).subtract(const Duration(microseconds: 1));
    final converter = ref.watch(currencyConverterProvider);
    final derivedAccountBalance = accounts.fold<double>(
      0,
      (sum, account) =>
          sum +
          converter.toBase(
            accountBalanceAt(
              account: account,
              date: monthEnd,
              histories: balanceHistories,
              entries: entries,
              investments: investments,
              purchases: purchases,
              sales: sales,
              receipts: allReceipts,
            ),
            account.currency,
          ),
    );
    final derivedPortfolio =
        investments.fold<double>(
          0,
          (sum, item) =>
              sum +
              converter.investmentValue(
                item,
                quantity: investmentSharesAt(
                  investment: item,
                  date: monthEnd,
                  purchases: purchases,
                  sales: sales,
                ),
              ),
        ) +
        physicalAssets.fold<double>(
          0,
          (sum, item) => sum + _physicalAssetValueAt(item, sales, monthEnd),
        );
    final snapshotAtMonthEnd = snapshots
        .where((snapshot) => !snapshot.capturedAt.isAfter(monthEnd))
        .lastOrNull;
    final accountBalance = balanceHistories.isNotEmpty
        ? derivedAccountBalance
        : snapshotAtMonthEnd?.accountBalance ?? derivedAccountBalance;
    final portfolio = derivedPortfolio;
    final vehicleValue = vehicles.fold<double>(
      0,
      (sum, item) =>
          sum +
          ((item.purchaseDate ?? item.createdAt).isAfter(monthEnd)
              ? 0
              : item.currentValue),
    );
    final invested =
        investments.fold<double>(0, (sum, item) {
          final quantity = investmentSharesAt(
            investment: item,
            date: monthEnd,
            purchases: purchases,
            sales: sales,
          );
          return sum +
              converter.toBase(
                quantity * item.purchasePrice +
                    (item.quantity <= 0
                        ? 0
                        : item.fees * quantity / item.quantity),
                item.instrumentCurrency,
              );
        }) +
        physicalAssets.fold<double>(
          0,
          (sum, item) =>
              sum +
              ((item.purchaseDate ?? item.createdAt).isAfter(monthEnd)
                  ? 0
                  : item.purchasePrice),
        );
    final thisMonth = entries.where((entry) {
      final period = budgetMonthOf(entry.bookingDate, entry.budgetMonth);
      return period.year == _selectedMonth.year &&
          period.month == _selectedMonth.month &&
          entry.sourceType != 'transfer' &&
          entry.sourceType != 'saving';
    });
    final income = thisMonth
        .where((entry) => entry.isIncome)
        .fold<double>(0, (sum, entry) => sum + entry.amount);
    final expenses = thisMonth
        .where((entry) => !entry.isIncome)
        .fold<double>(0, (sum, entry) => sum + entry.amount);
    final taxAllowance =
        ref.watch(preferencesProvider).valueOrNull?.taxAllowance ?? 1000;
    final accountCurrencies = {
      for (final account in accounts) account.id: account.currency,
    };
    // Several cards need the same years; compute each once per build.
    final projections = <int, List<ProjectedDividend>>{};
    List<ProjectedDividend> projectionFor(int year) => projections.putIfAbsent(
      year,
      () => buildDividendProjection(
        investments
            .where((item) => wasHeldDuringYear(item, purchases, sales, year))
            .toList(),
        schedules,
        taxAllowance,
        year,
        purchases,
        sales,
        accountCurrencies,
        includePhysicalAssets:
            ref
                .watch(preferencesProvider)
                .valueOrNull
                ?.includePhysicalAssetsInTaxAllowance ??
            false,
        converter: ref.watch(currencyConverterProvider),
      ),
    );
    final yearlyDividend = projectionFor(
      _selectedMonth.year,
    ).fold<double>(0, (sum, payment) => sum + payment.tax.net);
    final monthlyDividend = yearlyDividend / 12;
    final wealth = WealthColors.of(context);
    final netWorth = accountBalance + portfolio;
    final previousMonthEnd = DateTime(
      _selectedMonth.year,
      _selectedMonth.month,
    ).subtract(const Duration(microseconds: 1));
    final previousSnapshot = snapshots
        .where((snapshot) => !snapshot.capturedAt.isAfter(previousMonthEnd))
        .lastOrNull;
    final now = DateTime.now();
    final positions = investments
        .where(
          (item) =>
              investmentSharesAt(
                investment: item,
                date: monthEnd,
                purchases: purchases,
                sales: sales,
              ) >
              0,
        )
        .length;
    final width = MediaQuery.sizeOf(context).width;
    final padding = width < 600 ? 16.0 : 24.0;
    final receipts = ref.watch(dividendReceiptsProvider).valueOrNull;
    // Asked only once the confirmations are loaded, so nothing flashes.
    final pendingPayouts = receipts == null
        ? const <ProjectedDividend>[]
        : pendingDividends(
            [
              if (now.month == 1) ...projectionFor(now.year - 1),
              ...projectionFor(now.year),
            ],
            receipts,
            today: now,
          );

    final cockpit = _buildCockpitData(
      now: now,
      accounts: accounts,
      investments: investments,
      physicalAssets: physicalAssets,
      balanceHistories: balanceHistories,
      entries: entries,
      purchases: purchases,
      sales: sales,
      receipts: allReceipts,
      standingOrders: standingOrders,
      budgets: budgets,
      snapshots: snapshots,
      netWorth: netWorth,
      netWorthChange: previousSnapshot == null
          ? null
          : netWorth - previousSnapshot.totalNetWorth,
      income: income,
      expenses: expenses,
      dividends: [
        ...projectionFor(now.year),
        if (now.month == 12) ...projectionFor(now.year + 1),
      ],
      pendingPayouts: pendingPayouts.length,
    );

    return SingleChildScrollView(
      padding: EdgeInsets.all(padding),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Eyebrow(
                  '${weekdayName(now)}, ${now.day}. ${monthNames[now.month - 1]}',
                  color: wealth.muted,
                ),
              ),
              PageHeader(
                title:
                    '${_greeting(now)}, ${user?.displayName.split(' ').first ?? 'du'}',
                // Wraps on narrow phones instead of overflowing.
                action: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (width < desktopBreakpoint)
                      IconButton(
                        onPressed: () => showSearchOverlay(context, ref),
                        icon: const Icon(Icons.search_rounded),
                        tooltip: 'Suchen',
                      ),
                    if (width < desktopBreakpoint) const DesignSwitcher(),
                    IconButton(
                      onPressed: _customizeTiles,
                      icon: const Icon(Icons.dashboard_customize_outlined),
                      tooltip: 'Kacheln anpassen',
                    ),
                    _MonthSwitcher(
                      month: _selectedMonth,
                      onChanged: (value) =>
                          setState(() => _selectedMonth = value),
                    ),
                  ],
                ),
              ),
              Cockpit(data: cockpit, hidden: _hiddenTiles),
              const SizedBox(height: 16),
              // Below the main figures: answering it is a task, not the first
              // thing to read. "Zu prüfen" in the cockpit points here.
              if (pendingPayouts.isNotEmpty) ...[
                DividendPromptCard(pending: pendingPayouts),
                const SizedBox(height: 16),
              ],
              if (now.day <= 7)
                MonthReviewCard(
                  review: reviewMonth(
                    entries,
                    DateTime(now.year, now.month - 1),
                  ),
                ),
              DividendsThisMonthCard(
                today: now,
                payments: [
                  for (final payment in projectionFor(now.year))
                    if (payment.date.month == now.month) payment,
                ],
                received: {
                  for (final receipt in receipts ?? const <DividendReceipt>[])
                    if (receipt.deletedAt == null) receipt.id,
                },
              ),
              if (now.month >= 11)
                Builder(
                  builder: (context) {
                    final remaining = calculatePortfolioTaxYear(
                      year: now.year,
                      allowance: taxAllowance,
                      investments: investments,
                      schedules: schedules,
                      sales: sales,
                      purchases: purchases,
                      through: now,
                      converter: converter,
                    ).allowanceRemaining;
                    return AllowanceHarvestCard(
                      today: now,
                      remaining: remaining,
                      candidates: allowanceHarvest(
                        investments,
                        remaining,
                        converter,
                      ),
                    );
                  },
                ),
              const SizedBox(height: 16),
              const AllocationCard(),
              const SizedBox(height: 8),
              SectionTitle(
                'Kennzahlen',
                action: PopupMenuButton<String>(
                  tooltip: 'Reihenfolge',
                  icon: const Icon(Icons.sort_rounded),
                  initialValue: _sortMode,
                  onSelected: _setSortMode,
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'default', child: Text('Standard')),
                    PopupMenuItem(value: 'custom', child: Text('Eigene')),
                    PopupMenuItem(
                      value: 'alphabetical',
                      child: Text('Alphabetisch'),
                    ),
                  ],
                ),
              ),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth < 560
                      ? 1
                      : constraints.maxWidth < 980
                      ? 2
                      : 4;
                  const spacing = 16.0;
                  final width =
                      (constraints.maxWidth - spacing * (columns - 1)) /
                      columns;
                  final performance = invested == 0
                      ? null
                      : (portfolio - invested) / invested * 100;
                  final cards = <({String key, String title, Widget child})>[
                    (
                      key: 'portfolio',
                      title: 'Depotwert',
                      child: MetricCard(
                        title: 'Depotwert',
                        value: money(portfolio),
                        caption: performance == null
                            ? '$positions Positionen'
                            : '${performance >= 0 ? '+' : '−'} ${performance.abs().toStringAsFixed(2).replaceAll('.', ',')} % seit Kauf',
                        captionColor: performance == null
                            ? null
                            : wealth.amount(income: performance >= 0),
                        icon: Icons.show_chart_rounded,
                        onTap: () => openFinance(ref, 1),
                      ),
                    ),
                    (
                      key: 'dividends',
                      title: 'Dividenden p. a.',
                      child: MetricCard(
                        title: 'Dividenden p. a.',
                        value: money(yearlyDividend),
                        caption: '${money(monthlyDividend)} pro Monat',
                        icon: Icons.payments_outlined,
                        onTap: () => openFinance(ref, 2),
                      ),
                    ),
                    (
                      key: 'cashflow',
                      title: 'Freier Cashflow',
                      child: MetricCard(
                        title: 'Freier Cashflow',
                        value: signedMoney(
                          income - expenses,
                          income: income >= expenses,
                        ),
                        caption: 'Einnahmen minus Ausgaben',
                        icon: Icons.waterfall_chart_rounded,
                        color: wealth.amount(income: income >= expenses),
                        onTap: () =>
                            selectShellDestination(ref, ShellPage.household),
                      ),
                    ),
                    (
                      key: 'vehicles',
                      title: 'Inkl. Fahrzeuge',
                      child: MetricCard(
                        title: 'Inkl. Fahrzeuge',
                        value: money(netWorth + vehicleValue),
                        caption: '${money(vehicleValue)} Fahrzeugwert',
                        icon: Icons.directions_car_outlined,
                        color: wealth.neutral,
                        onTap: () =>
                            selectShellDestination(ref, ShellPage.vehicles),
                      ),
                    ),
                  ];
                  if (_sortMode == 'alphabetical') {
                    cards.sort((a, b) => a.title.compareTo(b.title));
                  } else if (_sortMode == 'custom') {
                    cards.sort(
                      (a, b) => _customOrder
                          .indexOf(a.key)
                          .compareTo(_customOrder.indexOf(b.key)),
                    );
                  }
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      for (final indexed in cards.indexed)
                        SizedBox(
                          width: width,
                          child: Column(
                            children: [
                              if (_sortMode == 'custom')
                                _CardMoveControls(
                                  canMoveUp: indexed.$1 > 0,
                                  canMoveDown: indexed.$1 < cards.length - 1,
                                  onMoveUp: () => _moveCard(
                                    indexed.$2.key,
                                    cards[indexed.$1 - 1].key,
                                  ),
                                  onMoveDown: () => _moveCard(
                                    indexed.$2.key,
                                    cards[indexed.$1 + 1].key,
                                  ),
                                ),
                              indexed.$2.child,
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              _MonthlyChart(entries: entries),
            ],
          ),
        ),
      ),
    );
  }

  CockpitData _buildCockpitData({
    required DateTime now,
    required List<Account> accounts,
    required List<Investment> investments,
    required List<PhysicalAsset> physicalAssets,
    required List<AccountBalanceHistory> balanceHistories,
    required List<LedgerEntry> entries,
    required List<InvestmentPurchase> purchases,
    required List<PortfolioSale> sales,
    required List<DividendReceipt> receipts,
    required List<StandingOrder> standingOrders,
    required List<CategoryBudget> budgets,
    required List<NetWorthSnapshot> snapshots,
    required double netWorth,
    required double? netWorthChange,
    required double income,
    required double expenses,
    required List<ProjectedDividend> dividends,
    required int pendingPayouts,
  }) {
    final converter = ref.read(currencyConverterProvider);
    final monthEnd = DateTime(
      now.year,
      now.month + 1,
    ).subtract(const Duration(microseconds: 1));

    // Free until the end of the current month, from the household accounts.
    final household = householdAccounts(
      accounts,
      investments: investments,
      physicalAssets: physicalAssets,
    );
    final balance = household.fold<double>(
      0,
      (sum, account) =>
          sum +
          converter.toBase(
            accountBalanceAt(
              account: account,
              date: now,
              histories: balanceHistories,
              entries: entries,
              investments: investments,
              purchases: purchases,
              sales: sales,
              receipts: receipts,
            ),
            account.currency,
          ),
    );
    // Notgroschen: household accounts plus savings accounts.
    final liquid =
        balance +
        accounts
            .where(
              (account) =>
                  account.usageType == 'savings' &&
                  !household.contains(account),
            )
            .fold<double>(
              0,
              (sum, account) =>
                  sum +
                  converter.toBase(
                    accountBalanceAt(
                      account: account,
                      date: now,
                      histories: balanceHistories,
                      entries: entries,
                      investments: investments,
                      purchases: purchases,
                      sales: sales,
                      receipts: receipts,
                    ),
                    account.currency,
                  ),
            );
    bool counts(LedgerEntry entry) =>
        entry.sourceType != 'transfer' && entry.sourceType != 'saving';
    final upcomingOrders = plannedStandingOrderBookings(
      standingOrders,
      after: now,
      through: now.add(const Duration(days: 30)),
    );
    final planned =
        entries
            .where(
              (e) =>
                  counts(e) &&
                  !e.isIncome &&
                  e.bookingDate.isAfter(now) &&
                  !e.bookingDate.isAfter(monthEnd),
            )
            .fold<double>(0, (sum, e) => sum + e.amount) +
        upcomingOrders
            .where(
              (item) =>
                  item.order.kind != 'income' && !item.date.isAfter(monthEnd),
            )
            .fold<double>(0, (sum, item) => sum + item.order.amount);
    final budgetProgress = buildBudgetProgress(
      budgets,
      entries,
      DateTime(now.year, now.month),
    );
    final free = calculateFreeToSpend(
      balance: balance,
      plannedExpenses: planned,
      budgets: budgetProgress,
      today: now,
    );

    // Net worth over the last six months.
    final since = DateTime(now.year, now.month - 6, now.day);
    final history = [
      for (final snapshot in snapshots)
        if (snapshot.capturedAt.isAfter(since)) snapshot.totalNetWorth,
      netWorth,
    ];

    // Income and expenses of the last six months.
    final cashflow = [
      for (var back = 5; back >= 0; back--)
        () {
          final month = DateTime(
            _selectedMonth.year,
            _selectedMonth.month - back,
          );
          var monthIncome = 0.0;
          var monthExpenses = 0.0;
          for (final entry in entries) {
            if (!counts(entry)) continue;
            final period = budgetMonthOf(entry.bookingDate, entry.budgetMonth);
            if (period.year != month.year || period.month != month.month) {
              continue;
            }
            if (entry.isIncome) {
              monthIncome += entry.amount;
            } else {
              monthExpenses += entry.amount;
            }
          }
          return CockpitMonth(
            monthNames[month.month - 1].substring(0, 3),
            monthIncome,
            monthExpenses,
          );
        }(),
    ];

    String orderTitle(StandingOrder order) => order.merchant.isNotEmpty
        ? order.merchant
        : order.description.isNotEmpty
        ? order.description
        : order.category;
    final until = now.add(const Duration(days: 30));
    final due = <CockpitDue>[
      for (final (:order, :date) in upcomingOrders)
        if (order.kind != 'transfer' && order.kind != 'saving')
          CockpitDue(
            date: date,
            title: orderTitle(order),
            amount: order.amount,
            income: order.kind == 'income',
          ),
      for (final entry in entries)
        if (counts(entry) &&
            entry.bookingDate.isAfter(now) &&
            entry.bookingDate.isBefore(until))
          CockpitDue(
            date: entry.bookingDate,
            title: entry.merchant.isEmpty ? entry.category : entry.merchant,
            amount: entry.amount,
            income: entry.isIncome,
          ),
      for (final payment in dividends)
        if (payment.paymentDateKnown &&
            payment.date.isAfter(now) &&
            payment.date.isBefore(until))
          CockpitDue(
            date: payment.date,
            title: 'Dividende ${payment.investment.name}',
            amount: payment.tax.net,
            income: true,
          ),
    ]..sort((a, b) => a.date.compareTo(b.date));

    final review = <CockpitReview>[
      // Opening a hint marks it as seen, so a legitimate double payment
      // or a known one-off does not stay on the list all month.
      for (final alert in bookingAlerts(entries, now))
        if (!_seenAlerts.contains(_alertKey(alert, now)))
          switch (alert) {
            CategoryAboveAverage(:final category, :final increase) =>
              CockpitReview(
                '$category: ${(increase * 100).round()} % über dem Schnitt',
                (ref) => _openAlert(ref, _alertKey(alert, now)),
              ),
            PossibleDuplicate(:final first) => CockpitReview(
              'Doppelt gebucht? '
              '${first.merchant.isNotEmpty ? first.merchant : first.description} '
              '${money(first.amount)}',
              (ref) => _openAlert(ref, _alertKey(alert, now)),
            ),
          },
      for (final (:account, :day) in ref.watch(accountsRunningLowProvider))
        CockpitReview(
          '${account.label} im Minus ab ${day.date.day}.${day.date.month}.',
          (ref) => openMore(ref, 'cashflow'),
        ),
      if (pendingPayouts > 0)
        CockpitReview(
          pendingPayouts == 1
              ? 'Dividende bestätigen'
              : '$pendingPayouts Dividenden bestätigen',
          (ref) => openFinance(ref, 2),
          count: pendingPayouts,
        ),
      for (final progress in budgetProgress)
        if (progress.ratio > 1)
          CockpitReview(
            'Budget ${progress.budget.category} überzogen',
            (ref) => openMore(ref, 'budgets'),
          ),
      for (final item in recentPriceIncreases(
        ref.watch(subscriptionsProvider),
        now,
      ))
        CockpitReview(
          '${item.merchant} teurer: +${money(item.priceChange)}',
          (ref) => openMore(ref, 'subscriptions'),
        ),
      for (final (:order, :date) in upcomingOrders)
        if (order.kind != 'income' &&
            date.difference(now) <= const Duration(days: 3))
          CockpitReview(
            '${orderTitle(order)} fällig am ${date.day}.${date.month}.',
            (ref) => openMore(ref, 'standingOrders'),
          ),
    ];

    final backup = ref.watch(backupStatusProvider).valueOrNull;
    return CockpitData(
      liquid: liquid,
      free: free,
      netWorth: netWorth,
      netWorthChange: netWorthChange,
      netWorthHistory: history,
      income: income,
      expenses: expenses,
      cashflow: cashflow,
      due: due,
      budgets: budgetProgress,
      recent: entries
          .where((e) => counts(e) && !e.bookingDate.isAfter(now))
          .take(8)
          .toList(),
      review: review,
      security: CockpitSecurity(
        appLock: ref.watch(appPinProvider).valueOrNull != null,
        lockAfter:
            ref.watch(lockDelayProvider).valueOrNull ??
            AppLifecycleGuard.lockAfter,
        lastBackup: backup?.writtenAt,
        backupFailed: backup != null && !backup.succeeded,
        serverConnected: ref.watch(serverConnectionProvider).isConnected,
      ),
    );
  }

  static String _alertKey(BookingAlert alert, DateTime now) => switch (alert) {
    CategoryAboveAverage(:final category) =>
      'category:$category:${now.year}-${now.month}',
    PossibleDuplicate(:final first, :final second) =>
      'duplicate:${first.id}:${second.id}',
  };

  Future<void> _openAlert(WidgetRef ref, String key) async {
    selectShellDestination(ref, ShellPage.household);
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    setState(() => _seenAlerts.add(key));
    final preferences = await SharedPreferences.getInstance();
    // Keep the list short: the newest 100 are plenty for 30 days of hints.
    final list = _seenAlerts.toList();
    await preferences.setStringList(
      'dashboard.seenAlerts.$userId',
      list.sublist(list.length > 100 ? list.length - 100 : 0),
    );
  }

  Future<void> _loadCardLayout(String userId) async {
    final preferences = await SharedPreferences.getInstance();
    final storedOrder = preferences.getStringList(
      'dashboard.cardOrder.$userId',
    );
    if (!mounted || _loadedForUser != userId) return;
    setState(() {
      _seenAlerts
        ..clear()
        ..addAll(
          preferences.getStringList('dashboard.seenAlerts.$userId') ?? const [],
        );
      _hiddenTiles = {
        ...?preferences.getStringList('cockpit.hiddenTiles.$userId'),
      };
      _sortMode =
          preferences.getString('dashboard.sortMode.$userId') ?? 'default';
      if (storedOrder != null) {
        _customOrder = [
          ...storedOrder.where(_defaultCardOrder.contains),
          ..._defaultCardOrder.where((key) => !storedOrder.contains(key)),
        ];
      }
    });
  }

  Future<void> _persistCardLayout() async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('dashboard.sortMode.$userId', _sortMode);
    await preferences.setStringList(
      'dashboard.cardOrder.$userId',
      _customOrder,
    );
  }

  Future<void> _customizeTiles() async {
    final hidden = await showDialog<Set<String>>(
      context: context,
      builder: (context) => _TilePicker(hidden: _hiddenTiles),
    );
    if (hidden == null || !mounted) return;
    setState(() => _hiddenTiles = hidden);
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setStringList(
      'cockpit.hiddenTiles.$userId',
      hidden.toList(),
    );
  }

  void _setSortMode(String value) {
    setState(() => _sortMode = value);
    _persistCardLayout();
  }

  void _moveCard(String key, String targetKey) {
    setState(() {
      final oldIndex = _customOrder.indexOf(key);
      final newIndex = _customOrder.indexOf(targetKey);
      final item = _customOrder.removeAt(oldIndex);
      _customOrder.insert(newIndex, item);
      _sortMode = 'custom';
    });
    _persistCardLayout();
  }
}

double _physicalAssetValueAt(
  PhysicalAsset asset,
  List<PortfolioSale> sales,
  DateTime at,
) {
  final purchaseDate = asset.purchaseDate ?? asset.createdAt;
  if (purchaseDate.isAfter(at)) return 0;
  if (asset.deletedAt != null &&
      !asset.deletedAt!.isAfter(at) &&
      !sales.any(
        (sale) => sale.physicalAssetId == asset.id && !sale.soldAt.isAfter(at),
      )) {
    return 0;
  }
  final laterSales = sales
      .where(
        (sale) => sale.physicalAssetId == asset.id && sale.soldAt.isAfter(at),
      )
      .fold<double>(0, (sum, sale) => sum + sale.quantity);
  return (asset.weightGrams + laterSales) * asset.currentPricePerGram;
}

class _CardMoveControls extends StatelessWidget {
  const _CardMoveControls({
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onMoveUp,
    required this.onMoveDown,
  });

  final bool canMoveUp;
  final bool canMoveDown;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      IconButton(
        tooltip: 'Nach oben',
        visualDensity: VisualDensity.compact,
        onPressed: canMoveUp ? onMoveUp : null,
        icon: const Icon(Icons.keyboard_arrow_up_rounded),
      ),
      IconButton(
        tooltip: 'Nach unten',
        visualDensity: VisualDensity.compact,
        onPressed: canMoveDown ? onMoveDown : null,
        icon: const Icon(Icons.keyboard_arrow_down_rounded),
      ),
    ],
  );
}

/// Checklist of cockpit tiles: unticked ones are hidden.
class _TilePicker extends StatefulWidget {
  const _TilePicker({required this.hidden});

  final Set<String> hidden;

  @override
  State<_TilePicker> createState() => _TilePickerState();
}

class _TilePickerState extends State<_TilePicker> {
  late final _hidden = {...widget.hidden};

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Kacheln anpassen'),
    content: SizedBox(
      width: 360,
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final MapEntry(:key, :value) in cockpitTiles.entries)
            CheckboxListTile(
              value: !_hidden.contains(key),
              title: Text(value),
              contentPadding: EdgeInsets.zero,
              onChanged: (shown) => setState(
                () => shown == true ? _hidden.remove(key) : _hidden.add(key),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => setState(_hidden.clear),
        child: const Text('Alle zeigen'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _hidden),
        child: const Text('Fertig'),
      ),
    ],
  );
}
