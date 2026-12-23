part of 'dashboard_page.dart';

class _MonthlyChart extends StatefulWidget {
  const _MonthlyChart({required this.entries});
  final List<LedgerEntry> entries;

  @override
  State<_MonthlyChart> createState() => _MonthlyChartState();
}

class _MonthlyChartState extends State<_MonthlyChart> {
  int _months = 6;
  final ScrollController _scrollController = ScrollController();
  bool _alignToCurrentMonth = true;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_alignToCurrentMonth) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        _alignToCurrentMonth = false;
      });
    }
    final currentMonth = DateTime.now();
    final totals = List<double>.filled(_months, 0);
    for (var index = 0; index < _months; index++) {
      final date = DateTime(
        currentMonth.year,
        currentMonth.month - (_months - 1 - index),
      );
      totals[index] = widget.entries
          .where((entry) {
            final period = budgetMonthOf(entry.bookingDate, entry.budgetMonth);
            return !entry.isIncome &&
                entry.sourceType != 'transfer' &&
                entry.sourceType != 'saving' &&
                period.year == date.year &&
                period.month == date.month;
          })
          .fold<double>(0, (sum, entry) => sum + entry.amount);
    }
    final maxValue = totals.fold<double>(
      0,
      (max, value) => value > max ? value : max,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ausgabenentwicklung',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(child: Text('Die vergangenen $_months Monate')),
                SizedBox(
                  width: 132,
                  child: SearchableDropdownButtonFormField<int>(
                    initialValue: _months,
                    isDense: true,
                    decoration: const InputDecoration(labelText: 'Monate'),
                    items: const [6, 12, 24, 36, 60]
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
            const SizedBox(height: 24),
            SizedBox(
              height: 236,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final chartWidth = _months <= 6
                      ? constraints.maxWidth
                      : _months * 82.0;
                  final chart = SizedBox(
                    width: chartWidth,
                    child: ChartReveal(
                      child: BarChart(
                        BarChartData(
                          maxY: maxValue <= 0 ? 100 : maxValue * 1.2,
                          borderData: FlBorderData(show: false),
                          gridData: const FlGridData(show: false),
                          barTouchData: BarTouchData(
                            enabled: true,
                            touchTooltipData: BarTouchTooltipData(
                              fitInsideHorizontally: true,
                              fitInsideVertically: true,
                              getTooltipColor: (_) =>
                                  chartTooltipColor(context),
                              getTooltipItem:
                                  (group, groupIndex, rod, rodIndex) =>
                                      BarTooltipItem(
                                        money(rod.toY),
                                        chartTooltipStyle(context),
                                      ),
                            ),
                          ),
                          titlesData: FlTitlesData(
                            topTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false),
                            ),
                            rightTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false),
                            ),
                            leftTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false),
                            ),
                            bottomTitles: AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                reservedSize: 34,
                                getTitlesWidget: (value, meta) {
                                  final date = DateTime(
                                    currentMonth.year,
                                    currentMonth.month -
                                        (_months - 1 - value.toInt()),
                                  );
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Text(shortMonthName(date)),
                                  );
                                },
                              ),
                            ),
                          ),
                          barGroups: [
                            for (var index = 0; index < totals.length; index++)
                              BarChartGroupData(
                                x: index,
                                barRods: [
                                  BarChartRodData(
                                    toY: totals[index],
                                    width: 20,
                                    color: WealthColors.of(context).expense,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                  if (_months <= 6) return chart;
                  return Scrollbar(
                    controller: _scrollController,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: _scrollController,
                      scrollDirection: Axis.horizontal,
                      child: chart,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _greeting(DateTime now) => now.hour < 11
    ? 'Guten Morgen'
    : now.hour < 18
    ? 'Hallo'
    : 'Guten Abend';

class _MonthSwitcher extends StatelessWidget {
  const _MonthSwitcher({required this.month, required this.onChanged});

  final DateTime month;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final current = month.year == now.year && month.month == now.month;
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        border: Border.all(color: WealthColors.of(context).border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Vorheriger Monat',
            visualDensity: VisualDensity.compact,
            onPressed: () => onChanged(DateTime(month.year, month.month - 1)),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: current
                ? null
                : () => onChanged(DateTime(now.year, now.month)),
            child: Tooltip(
              message: current ? '' : 'Zum aktuellen Monat',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                child: Text(
                  monthLabel(month),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Nächster Monat',
            visualDensity: VisualDensity.compact,
            onPressed: () => onChanged(DateTime(month.year, month.month + 1)),
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }
}
