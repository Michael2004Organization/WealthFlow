import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wealthflow_core/database/app_database.dart';

import '../../app/app_theme.dart';
import '../../core/category_style.dart';
import '../../core/providers.dart';
import '../../core/widgets/common_widgets.dart';
import '../household/household_page.dart' show showEntryEditor;
import '../household/standing_orders_page.dart';

/// One thing on a calendar day.
class CalendarItem {
  const CalendarItem({
    required this.date,
    required this.title,
    required this.amount,
    required this.kind,
    this.category = '',
    this.entry,
    this.isIncome = false,
  });

  /// Money comes in (income, dividend, planned income).
  final bool isIncome;

  final DateTime date;
  final String title;
  final double amount;
  final CalendarItemKind kind;
  final String category;

  /// The booking behind the item, to open it.
  final LedgerEntry? entry;
}

enum CalendarItemKind { income, expense, planned, dividend }

/// Bookings, due standing orders and dividends of [month], per day.
Map<int, List<CalendarItem>> calendarItems({
  required DateTime month,
  required List<LedgerEntry> entries,
  required List<StandingOrder> orders,
  required List<DividendReceipt> receipts,
  required Map<String, String> investmentNames,
  required DateTime today,
}) {
  final first = DateTime(month.year, month.month);
  final last = DateTime(month.year, month.month + 1, 0);
  bool inMonth(DateTime date) =>
      date.year == first.year && date.month == first.month;
  final days = <int, List<CalendarItem>>{};
  void add(CalendarItem item) => (days[item.date.day] ??= []).add(item);
  for (final entry in entries) {
    if (!inMonth(entry.bookingDate) ||
        entry.sourceType == 'transfer' ||
        entry.sourceType == 'saving') {
      continue;
    }
    add(
      CalendarItem(
        date: entry.bookingDate,
        title: entry.merchant.isNotEmpty
            ? entry.merchant
            : entry.description.isNotEmpty
            ? entry.description
            : entry.category,
        amount: entry.amount,
        kind: entry.isIncome
            ? CalendarItemKind.income
            : CalendarItemKind.expense,
        category: entry.category,
        entry: entry,
        isIncome: entry.isIncome,
      ),
    );
  }
  final todayDay = DateTime(today.year, today.month, today.day);
  if (!last.isBefore(todayDay)) {
    for (final (:order, :date) in plannedStandingOrderBookings(
      orders,
      after: first.isAfter(todayDay)
          ? first.subtract(const Duration(days: 1))
          : todayDay,
      through: last,
    )) {
      add(
        CalendarItem(
          date: date,
          title: order.merchant.isNotEmpty
              ? order.merchant
              : order.description.isNotEmpty
              ? order.description
              : order.category,
          amount: order.amount,
          kind: CalendarItemKind.planned,
          category: order.category,
          isIncome: order.kind == 'income',
        ),
      );
    }
  }
  for (final receipt in receipts) {
    if (receipt.deletedAt != null || !inMonth(receipt.paymentDate)) continue;
    add(
      CalendarItem(
        date: receipt.paymentDate,
        title: 'Dividende ${investmentNames[receipt.investmentId] ?? ''}'
            .trim(),
        amount: receipt.amount,
        kind: CalendarItemKind.dividend,
        isIncome: true,
      ),
    );
  }
  return days;
}

/// A month calendar of bookings, due standing orders and dividends.
class CalendarPage extends ConsumerStatefulWidget {
  const CalendarPage({super.key});

  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  int? _selectedDay = DateTime.now().day;

  void _shift(int months) => setState(() {
    _month = DateTime(_month.year, _month.month + months);
    final now = DateTime.now();
    _selectedDay = _month.year == now.year && _month.month == now.month
        ? now.day
        : null;
  });

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(ledgerEntriesProvider);
    if (!entries.hasValue) return const LoadingPlaceholder();
    final now = DateTime.now();
    final days = calendarItems(
      month: _month,
      entries: entries.value!,
      orders: ref.watch(standingOrdersProvider).valueOrNull ?? const [],
      receipts: ref.watch(dividendReceiptsProvider).valueOrNull ?? const [],
      investmentNames: {
        for (final item
            in ref.watch(allInvestmentsProvider).valueOrNull ?? const [])
          item.id: item.name,
      },
      today: now,
    );
    final colors = WealthColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final firstWeekday = DateTime(_month.year, _month.month).weekday;
    final dayCount = DateTime(_month.year, _month.month + 1, 0).day;
    final isCurrentMonth = _month.year == now.year && _month.month == now.month;
    final selected = _selectedDay == null
        ? const <CalendarItem>[]
        : days[_selectedDay] ?? const <CalendarItem>[];

    Widget dayCell(int day) {
      final items = days[day] ?? const [];
      final isSelected = day == _selectedDay;
      final isToday = isCurrentMonth && day == now.day;
      final kinds = {for (final item in items) item.kind};
      // Net of what was actually booked that day; planned orders are only
      // marked with a dot.
      final net = items.fold<double>(
        0,
        (sum, item) => switch (item.kind) {
          CalendarItemKind.income ||
          CalendarItemKind.dividend => sum + item.amount,
          CalendarItemKind.expense => sum - item.amount,
          CalendarItemKind.planned => sum,
        },
      );
      return InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        onTap: () => setState(() => _selectedDay = day),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          margin: const EdgeInsets.all(2),
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(
            color: isSelected ? scheme.primaryContainer : null,
            borderRadius: BorderRadius.circular(AppTheme.radiusControl),
            border: isToday ? Border.all(color: scheme.primary) : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '$day',
                style: TextStyle(
                  fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (kind, color) in [
                    (CalendarItemKind.income, colors.income),
                    (CalendarItemKind.expense, colors.expense),
                    (CalendarItemKind.planned, colors.warning),
                    (CalendarItemKind.dividend, colors.neutral),
                  ])
                    if (kinds.contains(kind))
                      Container(
                        width: 6,
                        height: 6,
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                      ),
                ],
              ),
              if (net.round() != 0)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    hideAmounts
                        ? '•••'
                        : '${net > 0 ? '+' : '−'}${germanNumber(net.abs(), 0)}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: net > 0 ? colors.income : colors.expense,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return MonthSwipe(
      onPrevious: () => _shift(-1),
      onNext: () => _shift(1),
      child: ListView(
        padding: EdgeInsets.all(
          MediaQuery.sizeOf(context).width < 600 ? 16 : 24,
        ),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Vormonat',
                        onPressed: () => _shift(-1),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Expanded(
                        child: Text(
                          '${monthNames[_month.month - 1]} ${_month.year}',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Nächster Monat',
                        onPressed: () => _shift(1),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              for (final name in const [
                                'Mo',
                                'Di',
                                'Mi',
                                'Do',
                                'Fr',
                                'Sa',
                                'So',
                              ])
                                Expanded(
                                  child: Center(
                                    child: Text(
                                      name,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.muted,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          GridView.count(
                            crossAxisCount: 7,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            childAspectRatio: .82,
                            children: [
                              for (var i = 1; i < firstWeekday; i++)
                                const SizedBox.shrink(),
                              for (var day = 1; day <= dayCount; day++)
                                dayCell(day),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 14,
                            runSpacing: 4,
                            alignment: WrapAlignment.center,
                            children: [
                              for (final (label, color) in [
                                ('Einnahme', colors.income),
                                ('Ausgabe', colors.expense),
                                ('Geplant', colors.warning),
                                ('Dividende', colors.neutral),
                              ])
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: color,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      label,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_selectedDay != null)
                    Text(
                      '$_selectedDay. ${monthNames[_month.month - 1]}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  const SizedBox(height: 8),
                  if (_selectedDay != null && selected.isEmpty)
                    const InlineEmpty(
                      text: 'An diesem Tag ist nichts gebucht oder geplant.',
                      icon: Icons.event_available_outlined,
                    ),
                  for (final item in selected)
                    Card(
                      child: ListTile(
                        onTap:
                            item.entry == null ||
                                item.entry!.sourceType == 'vehicle'
                            ? null
                            : () => showEntryEditor(
                                context,
                                ref,
                                entry: item.entry,
                              ),
                        leading: Icon(
                          switch (item.kind) {
                            CalendarItemKind.planned =>
                              Icons.event_repeat_rounded,
                            CalendarItemKind.dividend =>
                              Icons.trending_up_rounded,
                            _ =>
                              CategoryStyle.icon(item.category) ??
                                  (item.kind == CalendarItemKind.income
                                      ? Icons.south_west_rounded
                                      : Icons.north_east_rounded),
                          },
                          color: item.kind == CalendarItemKind.planned
                              ? colors.warning
                              : item.kind == CalendarItemKind.dividend
                              ? colors.neutral
                              : CategoryStyle.color(context, item.category),
                        ),
                        title: Text(item.title),
                        subtitle: Text(switch (item.kind) {
                          CalendarItemKind.planned => 'Dauerauftrag, geplant',
                          CalendarItemKind.dividend => 'Dividende',
                          _ => item.category,
                        }),
                        trailing: AmountText(
                          item.amount,
                          income: item.isIncome,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
