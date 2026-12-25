import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/budget_period.dart';
import 'package:wealthflow_core/finance/currency_conversion.dart';

import '../../app/app_theme.dart';
import '../../core/category_style.dart';
import '../../core/providers.dart';
import '../../core/widgets/bento.dart';
import '../../core/widgets/common_widgets.dart';

class StatisticsPage extends ConsumerStatefulWidget {
  const StatisticsPage({super.key});

  @override
  ConsumerState<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends ConsumerState<StatisticsPage> {
  static const _defaultCardOrder = [
    'topExpenses',
    'accounts',
    'portfolio',
    'categories',
    'cashflow',
    'vehicleCosts',
    'savings',
  ];
  String _periodMode = 'month';
  DateTime _periodAnchor = DateTime.now();

  /// The top expenses list shows its scrollbar permanently, which needs an
  /// explicit controller (there is no primary one inside the shell).
  final _topExpensesScroll = ScrollController();

  @override
  void dispose() {
    _topExpensesScroll.dispose();
    super.dispose();
  }

  DateTimeRange _customPeriod = DateTimeRange(
    start: DateTime(DateTime.now().year, DateTime.now().month, 1),
    end: DateTime.now(),
  );
  String _sortMode = 'default';
  List<String> _customOrder = [..._defaultCardOrder];
  String? _loadedForUser;

  @override
  Widget build(BuildContext context) {
    final accounts =
        ref.watch(accountsProvider).valueOrNull ?? const <Account>[];
    final investments =
        ref.watch(investmentsProvider).valueOrNull ?? const <Investment>[];
    final entries =
        ref.watch(ledgerEntriesProvider).valueOrNull ?? const <LedgerEntry>[];
    final costs =
        ref.watch(vehicleCostsProvider).valueOrNull ?? const <VehicleCost>[];
    final userId = ref.watch(currentUserIdProvider);
    if (userId != null && _loadedForUser != userId) {
      _loadedForUser = userId;
      Future<void>.microtask(() => _loadCardLayout(userId));
    }
    final cards = <({String key, String title, double height, Widget child})>[
      (
        key: 'topExpenses',
        title: 'Top-Ausgaben',
        height: 430,
        child: _buildTopExpenses(context, entries),
      ),
      (
        key: 'accounts',
        title: 'Kontostände',
        height: 430,
        child: _AccountsChart(
          accounts: accounts,
          converter: ref.watch(currencyConverterProvider),
        ),
      ),
      (
        key: 'portfolio',
        title: 'Depotentwicklung',
        height: 430,
        child: _PortfolioChart(investments: investments),
      ),
      (
        key: 'categories',
        title: 'Ausgabenkategorien',
        height: 430,
        child: _CategoryChart(
          entries: _expensesInPeriod(entries),
          period: _periodLabel,
        ),
      ),
      (
        key: 'cashflow',
        title: 'Cashflow',
        height: 430,
        child: _CashflowChart(entries: entries),
      ),
      (
        key: 'vehicleCosts',
        title: 'Fahrzeugkosten',
        height: 430,
        child: _VehicleCostChart(costs: costs),
      ),
      (
        key: 'savings',
        title: 'Sparentwicklung',
        height: 430,
        child: _SavingsChart(entries: entries),
      ),
    ];
    if (_sortMode == 'alphabetical') {
      cards.sort((a, b) => a.title.compareTo(b.title));
    } else if (_sortMode == 'custom') {
      cards.sort(
        (a, b) =>
            _customOrder.indexOf(a.key).compareTo(_customOrder.indexOf(b.key)),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Statistik',
                action: FilterPill<String>(
                  label: 'Reihenfolge',
                  icon: Icons.sort_rounded,
                  value: _sortMode,
                  options: const {
                    'default': 'Standard',
                    'custom': 'Eigene',
                    'alphabetical': 'Alphabetisch',
                  },
                  onSelected: _setSortMode,
                ),
              ),
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth < 820
                      ? constraints.maxWidth
                      : (constraints.maxWidth - 16) / 2;
                  return Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: [
                      for (final indexed in cards.indexed)
                        SizedBox(
                          width: width,
                          height:
                              indexed.$2.height +
                              (_sortMode == 'custom' ? 44 : 0),
                          child: Column(
                            children: [
                              if (_sortMode == 'custom')
                                _StatisticsMoveControls(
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
                              Expanded(child: indexed.$2.child),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The period chosen at "Top-Ausgaben", shared with the category chart.
  DateTimeRange get _periodRange => switch (_periodMode) {
    'year' => DateTimeRange(
      start: DateTime(_periodAnchor.year),
      end: DateTime(_periodAnchor.year, 12, 31, 23, 59, 59),
    ),
    'custom' => _customPeriod,
    _ => DateTimeRange(
      start: DateTime(_periodAnchor.year, _periodAnchor.month),
      end: DateTime(
        _periodAnchor.year,
        _periodAnchor.month + 1,
      ).subtract(const Duration(milliseconds: 1)),
    ),
  };

  String get _periodLabel {
    final range = _periodRange;
    return switch (_periodMode) {
      'year' => '${_periodAnchor.year}',
      'custom' =>
        '${DateFormat('dd.MM.yyyy').format(range.start)} – '
            '${DateFormat('dd.MM.yyyy').format(range.end)}',
      _ => '${monthNames[_periodAnchor.month - 1]} ${_periodAnchor.year}',
    };
  }

  /// Real spending in the chosen period, by its economic month: no income,
  /// transfers between own accounts or savings.
  List<LedgerEntry> _expensesInPeriod(List<LedgerEntry> entries) {
    final range = _periodRange;
    return entries.where((entry) {
      if (entry.isIncome ||
          entry.sourceType == 'transfer' ||
          entry.sourceType == 'saving') {
        return false;
      }
      final economicDate = ledgerEffectiveDate(
        entry.bookingDate,
        entry.budgetMonth,
      );
      return !economicDate.isBefore(range.start) &&
          !economicDate.isAfter(range.end);
    }).toList()..sort((a, b) => b.amount.compareTo(a.amount));
  }

  Widget _buildTopExpenses(BuildContext context, List<LedgerEntry> entries) {
    final top = _expensesInPeriod(entries);
    final label = _periodLabel;
    // Share of all expenses in the period, for the bars.
    final topTotal = top.fold<double>(0, (sum, entry) => sum + entry.amount);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Top-Ausgaben',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilterPill<String>(
                  label: 'Zeitraum',
                  icon: Icons.date_range_rounded,
                  value: _periodMode,
                  options: const {
                    'month': 'Monat',
                    'year': 'Jahr',
                    'custom': 'Benutzerdefiniert',
                  },
                  onSelected: (value) => setState(() => _periodMode = value),
                ),
                if (_periodMode != 'custom')
                  // Kept together so "‹ Dezember 2026 ›" never splits.
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Vorheriger Zeitraum',
                        onPressed: () => setState(
                          () => _periodAnchor = _periodMode == 'year'
                              ? DateTime(_periodAnchor.year - 1)
                              : DateTime(
                                  _periodAnchor.year,
                                  _periodAnchor.month - 1,
                                ),
                        ),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Text(
                        label,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      IconButton(
                        tooltip: 'Nächster Zeitraum',
                        onPressed: () => setState(
                          () => _periodAnchor = _periodMode == 'year'
                              ? DateTime(_periodAnchor.year + 1)
                              : DateTime(
                                  _periodAnchor.year,
                                  _periodAnchor.month + 1,
                                ),
                        ),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  )
                else
                  OutlinedButton.icon(
                    onPressed: _pickCustomPeriod,
                    icon: const Icon(Icons.date_range_rounded),
                    label: Text(label),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (top.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  'Keine Ausgaben in diesem Zeitraum.',
                  textAlign: TextAlign.center,
                ),
              )
            else
              SizedBox(
                height: 216,
                child: Scrollbar(
                  controller: _topExpensesScroll,
                  thumbVisibility: top.length > 3,
                  child: ListView.separated(
                    controller: _topExpensesScroll,
                    itemCount: top.take(10).length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final entry = top[index];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: IconTile(
                          size: 32,
                          icon:
                              CategoryStyle.icon(entry.category) ??
                              Icons.receipt_long_rounded,
                          background: CategoryStyle.color(
                            context,
                            entry.category,
                          ),
                          foreground: Colors.white,
                        ),
                        title: Text(
                          entry.merchant.isEmpty
                              ? entry.description
                              : entry.merchant,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${entry.category} · '
                              '${(entry.amount / topTotal * 100).round()} %',
                            ),
                            const SizedBox(height: 4),
                            ShareBar(share: entry.amount / topTotal, height: 4),
                          ],
                        ),
                        trailing: AmountText(entry.amount, income: false),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickCustomPeriod() async {
    final selected = await showDialog<DateTimeRange>(
      context: context,
      builder: (context) => _CompactDateRangeDialog(
        initialRange: _customPeriod,
        firstDate: DateTime(2000),
        lastDate: DateTime.now().add(const Duration(days: 3650)),
      ),
    );
    if (selected != null) {
      setState(
        () => _customPeriod = DateTimeRange(
          start: selected.start,
          end: DateTime(
            selected.end.year,
            selected.end.month,
            selected.end.day,
            23,
            59,
            59,
          ),
        ),
      );
    }
  }

  Future<void> _loadCardLayout(String userId) async {
    final preferences = await SharedPreferences.getInstance();
    final storedOrder = preferences.getStringList(
      'statistics.cardOrder.$userId',
    );
    if (!mounted || _loadedForUser != userId) return;
    setState(() {
      _sortMode =
          preferences.getString('statistics.sortMode.$userId') ?? 'default';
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
    await preferences.setString('statistics.sortMode.$userId', _sortMode);
    await preferences.setStringList(
      'statistics.cardOrder.$userId',
      _customOrder,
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

class _StatisticsMoveControls extends StatelessWidget {
  const _StatisticsMoveControls({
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

class _CompactDateRangeDialog extends StatefulWidget {
  const _CompactDateRangeDialog({
    required this.initialRange,
    required this.firstDate,
    required this.lastDate,
  });

  final DateTimeRange initialRange;
  final DateTime firstDate;
  final DateTime lastDate;

  @override
  State<_CompactDateRangeDialog> createState() =>
      _CompactDateRangeDialogState();
}

class _CompactDateRangeDialogState extends State<_CompactDateRangeDialog> {
  late DateTime _start = widget.initialRange.start;
  late DateTime _end = widget.initialRange.end;
  bool _editingEnd = false;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Zeitraum wählen'),
    content: SizedBox(
      width: 360,
      height: 390,
      child: Column(
        children: [
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(
                value: false,
                label: Text('Von ${DateFormat('dd.MM.yyyy').format(_start)}'),
              ),
              ButtonSegment(
                value: true,
                label: Text('Bis ${DateFormat('dd.MM.yyyy').format(_end)}'),
              ),
            ],
            selected: {_editingEnd},
            onSelectionChanged: (value) =>
                setState(() => _editingEnd = value.first),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: CalendarDatePicker(
              key: ValueKey((_editingEnd, _start, _end)),
              initialDate: _editingEnd ? _end : _start,
              firstDate: widget.firstDate,
              lastDate: widget.lastDate,
              onDateChanged: (date) {
                setState(() {
                  if (_editingEnd) {
                    _end = date.isBefore(_start) ? _start : date;
                  } else {
                    _start = date;
                    if (_end.isBefore(_start)) _end = _start;
                    _editingEnd = true;
                  }
                });
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        onPressed: () =>
            Navigator.pop(context, DateTimeRange(start: _start, end: _end)),
        child: const Text('Übernehmen'),
      ),
    ],
  );
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.title, required this.child, this.details});
  final String title;
  final Widget child;
  final Widget? details;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          Expanded(child: child),
          if (details != null)
            ExpansionTile(
              initiallyExpanded: false,
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              title: const Text('Angezeigte Werte'),
              children: [details!],
            ),
        ],
      ),
    ),
  );
}

class _AccountsChart extends StatelessWidget {
  const _AccountsChart({required this.accounts, required this.converter});
  final List<Account> accounts;
  final CurrencyConverter converter;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    double value(Account account) =>
        converter.toBase(account.balance, account.currency);
    // A pie can only show what is there; accounts in the minus are named
    // below it instead of appearing as a large slice.
    final positive = accounts.where((account) => value(account) > 0).toList();
    final negative = accounts.where((account) => value(account) < 0).toList();
    final total = positive.fold<double>(0, (sum, item) => sum + value(item));
    return _ChartCard(
      title: 'Kontostände',
      details: SizedBox(
        height: 110,
        child: ListView(
          children: [
            for (final account in accounts)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(account.label),
                trailing: Text(
                  money(account.balance, currency: account.currency),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
          ],
        ),
      ),
      child: accounts.isEmpty
          ? const InlineEmpty(text: 'Noch keine Kontodaten')
          : Column(
              children: [
                Expanded(
                  child: positive.isEmpty
                      ? Center(
                          child: Text(
                            'Kein Konto im Plus',
                            style: TextStyle(color: colors.muted),
                          ),
                        )
                      : _RingWithLegend(
                          total: total,
                          caption: 'im Plus',
                          slices: [
                            for (final (index, account) in positive.indexed)
                              (
                                label: account.label,
                                value: value(account),
                                color:
                                    colors.chart[index % colors.chart.length],
                              ),
                          ],
                        ),
                ),
                if (negative.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Im Minus: ${negative.map((account) => '${account.label} ${money(account.balance, currency: account.currency)}').join(' · ')}',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: colors.expense),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _PortfolioChart extends ConsumerWidget {
  const _PortfolioChart({required this.investments});
  final List<Investment> investments;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final converter = ref.watch(currencyConverterProvider);
    final visible = [...investments]
      ..sort(
        (a, b) => (converter.investmentValue(
          b,
        )).compareTo(converter.investmentValue(a)),
      );
    return _ChartCard(
      title: 'Depotentwicklung',
      details: SizedBox(
        height: 110,
        child: ListView(
          children: [
            for (final item in visible.take(6))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(item.name),
                trailing: Text(
                  money(converter.investmentValue(item)),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
          ],
        ),
      ),
      child: visible.isEmpty
          ? const InlineEmpty(text: 'Noch keine Portfoliodaten')
          : _PositionBars(investments: visible.take(6).toList()),
    );
  }
}

class _PositionBars extends ConsumerWidget {
  const _PositionBars({required this.investments});

  final List<Investment> investments;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final converter = ref.watch(currencyConverterProvider);
    final maximum = investments
        .map((item) => converter.investmentValue(item))
        .fold<double>(0, (max, value) => value > max ? value : max);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in investments)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Column(
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      money(converter.investmentValue(item)),
                      maxLines: 1,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: FractionallySizedBox(
                        heightFactor: maximum <= 0
                            ? 0
                            : (converter.investmentValue(item) / maximum).clamp(
                                .04,
                                1,
                              ),
                        widthFactor: .62,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(5),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    item.name,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _CategoryChart extends StatelessWidget {
  const _CategoryChart({required this.entries, required this.period});

  /// Expenses of the period chosen at "Top-Ausgaben".
  final List<LedgerEntry> entries;
  final String period;
  @override
  Widget build(BuildContext context) {
    final values = <String, double>{};
    for (final entry in entries) {
      values.update(
        entry.category,
        (value) => value + entry.amount,
        ifAbsent: () => entry.amount,
      );
    }
    final sorted = values.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final shown = sorted
        .take(7)
        .fold<double>(0, (sum, item) => sum + item.value);
    return _ChartCard(
      title: 'Ausgabenkategorien · $period',
      details: SizedBox(
        height: 110,
        child: ListView(
          children: [
            for (final item in sorted.take(7))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(item.key),
                trailing: Text(
                  money(item.value),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
          ],
        ),
      ),
      child: sorted.isEmpty
          ? const InlineEmpty(text: 'Keine Ausgaben in diesem Zeitraum')
          : _RingWithLegend(
              total: shown,
              caption: sorted.length > 7 ? 'Top 7' : 'gesamt',
              slices: [
                for (final item in sorted.take(7))
                  (
                    label: item.key,
                    value: item.value,
                    color: CategoryStyle.color(context, item.key),
                  ),
              ],
            ),
    );
  }
}

/// A ring with the total in its middle and a legend with shares beside it:
/// labels inside the ring overlap as soon as slices get small.
class _RingWithLegend extends StatelessWidget {
  const _RingWithLegend({
    required this.total,
    required this.caption,
    required this.slices,
  });

  final double total;
  final String caption;
  final List<({String label, double value, Color color})> slices;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    return Row(
      children: [
        Expanded(
          child: Stack(
            alignment: Alignment.center,
            children: [
              PieChart(
                PieChartData(
                  centerSpaceRadius: 46,
                  sectionsSpace: 2,
                  sections: [
                    for (final slice in slices)
                      PieChartSectionData(
                        value: slice.value,
                        title: '',
                        radius: 22,
                        color: slice.color,
                      ),
                  ],
                ),
              ),
              SizedBox(
                width: 80,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        money(total),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(
                      caption,
                      style: TextStyle(fontSize: 11, color: colors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 140,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final slice in slices)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: slice.color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          slice.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      Text(
                        total <= 0 ? '–' : _percent(slice.value / total),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CashflowChart extends StatefulWidget {
  const _CashflowChart({required this.entries});
  final List<LedgerEntry> entries;

  @override
  State<_CashflowChart> createState() => _CashflowChartState();
}

class _CashflowChartState extends State<_CashflowChart> {
  int _months = 6;
  final ScrollController _chartScrollController = ScrollController();
  bool _alignToCurrentMonth = true;

  @override
  void dispose() {
    _chartScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_alignToCurrentMonth) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_chartScrollController.hasClients) return;
        _chartScrollController.jumpTo(
          _chartScrollController.position.maxScrollExtent,
        );
        _alignToCurrentMonth = false;
      });
    }
    final now = DateTime.now();
    final start = DateTime(now.year, now.month - _months + 1);
    final end = DateTime(now.year, now.month);
    final count = ((end.year - start.year) * 12 + end.month - start.month + 1)
        .clamp(1, 60);
    final periods = List.generate(
      count,
      (index) => DateTime(start.year, start.month + index),
    );
    final income = List<double>.filled(count, 0);
    final expense = List<double>.filled(count, 0);
    for (var index = 0; index < count; index++) {
      final date = periods[index];
      for (final entry in widget.entries.where((e) {
        final period = budgetMonthOf(e.bookingDate, e.budgetMonth);
        return period.year == date.year &&
            period.month == date.month &&
            e.sourceType != 'transfer' &&
            e.sourceType != 'saving';
      })) {
        (entry.isIncome ? income : expense)[index] += entry.amount;
      }
    }
    return _ChartCard(
      title: 'Cashflow',
      child: Column(
        children: [
          Row(
            children: [
              // Legends wrap on narrow phones instead of overflowing.
              Expanded(
                child: Wrap(
                  spacing: 18,
                  runSpacing: 4,
                  children: [
                    _LegendDot(
                      color: WealthColors.of(context).income,
                      label: 'Einnahmen',
                    ),
                    _LegendDot(
                      color: WealthColors.of(context).expense,
                      label: 'Ausgaben',
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 116,
                child: SearchableDropdownButtonFormField<int>(
                  initialValue: _months,
                  isDense: true,
                  decoration: const InputDecoration(labelText: 'Monate'),
                  items: const [6, 12, 24, 36]
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text('$value'),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() {
                        _months = value;
                        _alignToCurrentMonth = true;
                      });
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final chartWidth = count <= 6
                    ? constraints.maxWidth
                    : count * 92.0;
                final chart = SizedBox(
                  width: chartWidth,
                  child: ChartReveal(
                    child: BarChart(
                      BarChartData(
                        barTouchData: BarTouchData(
                          enabled: true,
                          touchTooltipData: BarTouchTooltipData(
                            fitInsideHorizontally: true,
                            fitInsideVertically: true,
                            getTooltipColor: (_) => chartTooltipColor(context),
                            getTooltipItem: (group, groupIndex, rod, rodIndex) {
                              final date = periods[group.x];
                              final label = rodIndex == 0
                                  ? 'Einnahmen'
                                  : 'Ausgaben';
                              return BarTooltipItem(
                                '${monthNames[date.month - 1]} ${date.year}\n'
                                '$label: ${money(rod.toY)}',
                                chartTooltipStyle(context),
                              );
                            },
                          ),
                        ),
                        borderData: FlBorderData(show: false),
                        gridData: FlGridData(
                          drawVerticalLine: false,
                          getDrawingHorizontalLine: (_) => FlLine(
                            color: Theme.of(
                              context,
                            ).dividerColor.withValues(alpha: .18),
                          ),
                        ),
                        titlesData: FlTitlesData(
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 54,
                              getTitlesWidget: (value, meta) => Text(
                                hideAmounts
                                    ? '•••'
                                    : NumberFormat.compactCurrency(
                                        locale: 'de_DE',
                                        symbol: '€',
                                        decimalDigits: 0,
                                      ).format(value),
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ),
                          ),
                          topTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          rightTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 26,
                              getTitlesWidget: (value, meta) {
                                final index = value.toInt();
                                if (index < 0 || index >= periods.length) {
                                  return const SizedBox.shrink();
                                }
                                final date = periods[index];
                                return Padding(
                                  padding: const EdgeInsets.only(top: 5),
                                  child: Text(
                                    monthNames[date.month - 1].substring(0, 3),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        barGroups: [
                          for (var i = 0; i < count; i++)
                            BarChartGroupData(
                              x: i,
                              barsSpace: 3,
                              barRods: [
                                BarChartRodData(
                                  toY: income[i],
                                  width: 14,
                                  color: WealthColors.of(context).income,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                BarChartRodData(
                                  toY: expense[i],
                                  width: 14,
                                  color: WealthColors.of(context).expense,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                );
                if (count <= 6) return chart;
                return Scrollbar(
                  controller: _chartScrollController,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _chartScrollController,
                    scrollDirection: Axis.horizontal,
                    child: chart,
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 112,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              reverse: false,
              itemCount: count.clamp(0, 4),
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final sourceIndex = count - count.clamp(0, 4) + index;
                final date = periods[sourceIndex];
                return SizedBox(
                  width: 148,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        monthNames[date.month - 1],
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        'Einnahmen  ${money(income[sourceIndex])}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: WealthColors.of(context).income,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Ausgaben  ${money(expense[sourceIndex])}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: WealthColors.of(context).expense,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Saldo  ${money(income[sourceIndex] - expense[sourceIndex])}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: income[sourceIndex] - expense[sourceIndex] >= 0
                              ? WealthColors.of(context).income
                              : WealthColors.of(context).expense,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _VehicleCostChart extends StatelessWidget {
  const _VehicleCostChart({required this.costs});
  final List<VehicleCost> costs;
  @override
  Widget build(BuildContext context) {
    final categories = <String, double>{};
    for (final cost in costs) {
      categories.update(
        cost.category,
        (value) => value + cost.amount,
        ifAbsent: () => cost.amount,
      );
    }
    final sorted = categories.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final total = sorted.fold<double>(0, (sum, item) => sum + item.value);
    return _ChartCard(
      title: 'Fahrzeugkosten',
      child: sorted.isEmpty
          ? const InlineEmpty(text: 'Noch keine Fahrzeugkosten')
          : ListView.separated(
              itemCount: sorted.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final item = sorted[index];
                final share = total <= 0 ? 0.0 : item.value / total;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.key,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          '${money(item.value)}  ·  ${germanNumber((share * 100), 1)} %',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    LinearProgressIndicator(
                      value: share,
                      minHeight: 10,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ],
                );
              },
            ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: const SizedBox.square(dimension: 10),
      ),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
    ],
  );
}

class _SavingsChart extends StatelessWidget {
  const _SavingsChart({required this.entries});
  final List<LedgerEntry> entries;
  @override
  Widget build(BuildContext context) {
    final income = entries
        .where((e) => e.isIncome)
        .fold<double>(0, (sum, e) => sum + e.amount);
    final expense = entries
        .where((e) => !e.isIncome)
        .fold<double>(0, (sum, e) => sum + e.amount);
    final rate = income <= 0
        ? 0.0
        : ((income - expense) / income).clamp(0.0, 1.0);
    return _ChartCard(
      title: 'Sparquote',
      child: Center(
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.square(
              dimension: 190,
              child: CircularProgressIndicator(
                value: rate,
                strokeWidth: 22,
                strokeCap: StrokeCap.round,
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${germanNumber((rate * 100), 1)} %',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Text('Sparquote'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _percent(double share) =>
    share > 0 && share < .005 ? '< 1 %' : '${(share * 100).round()} %';
