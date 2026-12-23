import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/category_budget.dart';
import 'package:wealthflow_core/finance/free_to_spend.dart';
import 'package:wealthflow_core/finance/goals_and_alerts.dart';
import 'package:wealthflow_core/finance/amount_input.dart';
import 'package:wealthflow_core/finance/quick_entry.dart';

import '../../app/app_theme.dart';
import '../../app/design.dart';
import '../../core/category_style.dart';
import '../../core/providers.dart';
import '../../core/security/device_security.dart';
import '../../core/widgets/common_widgets.dart';
import 'quick_booking.dart';

/// Something due soon: standing order, dividend or future booking.
class CockpitDue {
  const CockpitDue({
    required this.date,
    required this.title,
    required this.amount,
    required this.income,
  });

  final DateTime date;
  final String title;
  final double amount;
  final bool income;
}

/// One month of the cashflow chart.
class CockpitMonth {
  const CockpitMonth(this.label, this.income, this.expenses);

  final String label;
  final double income;
  final double expenses;
}

/// Everything the cockpit shows, computed by the dashboard.
class CockpitData {
  const CockpitData({
    required this.free,
    required this.netWorth,
    required this.netWorthChange,
    required this.netWorthHistory,
    required this.income,
    required this.expenses,
    required this.cashflow,
    required this.due,
    required this.budgets,
    required this.recent,
    required this.review,
    required this.security,
    this.liquid = 0,
  });

  final FreeToSpend free;

  /// Money on household and savings accounts, available at short notice.
  final double liquid;
  final double netWorth;

  /// Change against the end of the previous month, if known.
  final double? netWorthChange;

  /// Net worth over the last months, oldest first, ending with today.
  final List<double> netWorthHistory;
  final double income;
  final double expenses;
  final List<CockpitMonth> cashflow;
  final List<CockpitDue> due;
  final List<BudgetProgress> budgets;
  final List<LedgerEntry> recent;

  /// Things that need a decision, e.g. "2 Dividenden bestätigen".
  final List<CockpitReview> review;
  final CockpitSecurity security;

  /// The finished months of [cashflow], at most the last three.
  List<CockpitMonth> get _finishedMonths {
    if (cashflow.length < 2) return const [];
    final finished = cashflow.sublist(0, cashflow.length - 1);
    return finished.sublist(math.max(0, finished.length - 3));
  }

  /// Average spending of the last finished months.
  double get averageExpenses {
    final months = _finishedMonths.where((m) => m.income + m.expenses > 0);
    if (months.isEmpty) return expenses;
    return months.fold<double>(0, (sum, m) => sum + m.expenses) / months.length;
  }

  /// Average of income minus spending in the last finished months.
  double get monthlySaving {
    final months = _finishedMonths.where((m) => m.income + m.expenses > 0);
    if (months.isEmpty) return income - expenses;
    return months.fold<double>(0, (sum, m) => sum + m.income - m.expenses) /
        months.length;
  }

  /// Share of income that was not spent this month; null without income.
  double? get savingsRate =>
      income <= 0 ? null : ((income - expenses) / income).clamp(-9.99, 1);
}

class CockpitReview {
  const CockpitReview(this.label, this.onOpen, {this.count = 1});

  final String label;

  /// How many things this line stands for, e.g. 2 dividends.
  final int count;
  final void Function(WidgetRef ref) onOpen;
}

class CockpitSecurity {
  const CockpitSecurity({
    required this.appLock,
    required this.lockAfter,
    required this.lastBackup,
    required this.backupFailed,
    required this.serverConnected,
  });

  final bool appLock;
  final Duration lockAfter;
  final DateTime? lastBackup;
  final bool backupFailed;
  final bool serverConnected;

  /// Everything fine: lock on and a backup from the last 7 days.
  bool get ok =>
      appLock &&
      !backupFailed &&
      lastBackup != null &&
      DateTime.now().difference(lastBackup!) < const Duration(days: 7);
}

/// The cockpit: "Frei bis Monatsende" as the eye-catcher, then tiles.
class Cockpit extends ConsumerWidget {
  const Cockpit({required this.data, this.hidden = const {}, super.key});

  final CockpitData data;

  /// Keys from [cockpitTiles] the user switched off.
  final Set<String> hidden;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LayoutBuilder(
      builder: (context, constraints) => _CockpitLayout(
        data: data,
        wide: constraints.maxWidth >= 900,
        hidden: hidden,
      ),
    );
  }
}

/// Tiles the user can hide, with their names in "Kacheln anpassen".
/// "Frei bis Monatsende" always stays: it is what the page is for.
const cockpitTiles = {
  'savings': 'Sparquote',
  'review': 'Zu prüfen',
  'quickEntry': 'Schnelleingabe',
  'due': 'Fällig',
  'netWorth': 'Vermögen',
  'cashflow': 'Cashflow (nur PC)',
  'recent': 'Letzte Buchungen (nur PC)',
  'emergency': 'Notgroschen',
  'goal': 'Vermögensziel',
  'budgets': 'Budgets',
  'security': 'Sicherheit',
};

// ─── Helpers ────────────────────────────────────────────────────────────────

String _hidden(WidgetRef ref, String text) =>
    ref.watch(privacyModeProvider) ? '•••• €' : text;

String _percent(double ratio) =>
    '${(ratio * 100).round().toString().replaceAll('.', ',')} %';

String _shortDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.';

TextStyle _number(BuildContext context, double size, {Color? color}) {
  final style = DesignStyle.of(context);
  return TextStyle(
    fontFamily: style.numberFont,
    fontSize: size,
    fontWeight: FontWeight.w800,
    letterSpacing: -size / 40,
    height: 1.05,
    color: color,
    fontFeatures: AppTheme.tabular,
  );
}

/// Small caption above a tile's content.
class _Label extends StatelessWidget {
  const _Label(this.text, {this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: color ?? colors.muted,
      ),
    );
  }
}

/// Surface of one tile: a thin line, or a soft fill when [color] is set.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.child,
    this.onTap,
    this.color,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final style = DesignStyle.of(context);
    final colors = WealthColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(style.radiusCard);
    final border = style.outlinedCards && color == null
        ? Border.all(color: colors.border)
        : null;
    final background = color ?? scheme.surface;
    return Semantics(
      label: semanticLabel,
      button: onTap != null,
      child: Material(
        color: background,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(borderRadius: radius, border: border),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Lays [children] out as a wrapping grid; each child spans `flex` of
/// [columns] columns and takes the full width below [columns] == 1.
/// Tiles in rows of [columns] units. Tiles in one row share the height of
/// the tallest, so the cockpit reads as an even grid.
class _Grid extends StatelessWidget {
  const _Grid({required this.columns, required this.children});

  final int columns;
  final List<(int flex, Widget child)> children;

  static const gap = 14.0;

  @override
  Widget build(BuildContext context) {
    final rows = <List<(int, Widget)>>[];
    var used = columns;
    for (final (flex, child) in children) {
      final span = flex.clamp(1, columns);
      if (used + span > columns) {
        rows.add([]);
        used = 0;
      }
      rows.last.add((span, child));
      used += span;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, row) in rows.indexed) ...[
          if (index > 0) const SizedBox(height: gap),
          if (row.length == 1 && row.single.$1 == columns)
            row.single.$2
          else
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, (span, child)) in row.indexed) ...[
                    if (i > 0) const SizedBox(width: gap),
                    Expanded(flex: span, child: child),
                  ],
                  // Keeps a short last row at its column width.
                  if (row.fold<int>(0, (sum, item) => sum + item.$1) < columns)
                    Spacer(
                      flex:
                          columns -
                          row.fold<int>(0, (sum, item) => sum + item.$1),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

// ─── Tiles ──────────────────────────────────────────────────────────────────

/// "Frei bis Monatsende" – the number the cockpit is built around.
class _FreeTile extends ConsumerWidget {
  const _FreeTile({required this.data, this.large = true});

  final CockpitData data;
  final bool large;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = WealthColors.of(context);
    final free = data.free;
    final onHero = colors.onHero;
    final muted = colors.onHero.withValues(alpha: .9);
    final negative = free.free < 0;
    return _Tile(
      color: colors.hero,
      semanticLabel: 'Frei bis Monatsende',
      onTap: () => selectShellDestination(ref, ShellPage.household),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _Label(
                  'Frei bis ${free.lastDay}. ${monthNames[free.month.month - 1]}',
                  color: muted,
                ),
              ),
              Text(
                free.daysLeft == 1
                    ? 'letzter Tag'
                    : 'noch ${free.daysLeft} Tage',
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            // Counts to the new figure when it changes, e.g. after a booking.
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: free.free),
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => Text(
                _hidden(ref, money(value)),
                style: _number(context, large ? 52 : 40, color: onHero),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            negative
                ? 'Mehr verplant als auf dem Konto'
                : '≈ ${_hidden(ref, money(free.perDay))} pro Tag',
            style: TextStyle(fontSize: 14, color: muted),
          ),
          const SizedBox(height: 4),
          Text(
            '${_hidden(ref, money(free.balance))} Konto − '
            '${_hidden(ref, money(free.planned))} geplant − '
            '${_hidden(ref, money(free.reserved))} Budgets',
            style: TextStyle(fontSize: 12, color: muted),
          ),
          const SizedBox(height: 14),
          _Progress(
            value: free.budgetUse ?? free.monthProgress,
            marker: free.monthProgress,
            color: colors.onHero,
            track: colors.onHero.withValues(alpha: .25),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  free.budgetUse == null
                      ? 'Keine Budgets angelegt'
                      : 'Budgets zu ${_percent(free.budgetUse!)} genutzt',
                  style: TextStyle(fontSize: 11, color: muted),
                ),
              ),
              Text(
                'Monat zu ${_percent(free.monthProgress)} vorbei',
                style: TextStyle(fontSize: 11, color: muted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Bar with an optional marker (where the month stands).
class _Progress extends StatelessWidget {
  const _Progress({
    required this.value,
    required this.color,
    required this.track,
    this.marker,
    this.height = 6,
  });

  final double value;
  final double? marker;
  final Color color;
  final Color track;
  final double height;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(height / 2);
    // The fixed height lets the grid measure rows without the LayoutBuilder.
    return SizedBox(
      height: height + 4,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return Stack(
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: height,
                decoration: BoxDecoration(color: track, borderRadius: radius),
              ),
              Container(
                height: height,
                width: width * value.clamp(0, 1),
                decoration: BoxDecoration(color: color, borderRadius: radius),
              ),
              if (marker != null)
                Positioned(
                  left: (width * marker!.clamp(0, 1) - 1).clamp(0, width - 2),
                  child: Container(width: 2, height: height + 4, color: color),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _NetWorthTile extends ConsumerWidget {
  const _NetWorthTile({required this.data, this.chartHeight = 120});

  final CockpitData data;
  final double chartHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = WealthColors.of(context);
    final change = data.netWorthChange;
    return _Tile(
      semanticLabel: 'Nettovermögen',
      onTap: () => openFinance(ref, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Label('Nettovermögen'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Text(
                _hidden(ref, money(data.netWorth)),
                style: _number(context, 30),
              ),
              if (change != null)
                Text(
                  '${change >= 0 ? '▲' : '▼'} '
                  '${_hidden(ref, money(change.abs()))} zum Vormonat',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colors.amount(income: change >= 0),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: chartHeight,
            width: double.infinity,
            child: data.netWorthHistory.length < 2
                ? Center(
                    child: Text(
                      'Verlauf erscheint nach dem ersten Monat',
                      style: TextStyle(color: colors.muted, fontSize: 12),
                    ),
                  )
                : CustomPaint(
                    painter: _LinePainter(
                      values: data.netWorthHistory,
                      color: colors.income,
                      fill: true,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({required this.values, required this.color, this.fill = true});

  final List<double> values;
  final Color color;
  final bool fill;

  @override
  void paint(Canvas canvas, Size size) {
    final low = values.reduce((a, b) => a < b ? a : b);
    final high = values.reduce((a, b) => a > b ? a : b);
    final span = high - low == 0 ? 1 : high - low;
    final points = [
      for (var i = 0; i < values.length; i++)
        Offset(
          size.width * i / (values.length - 1),
          size.height - 4 - (values[i] - low) / span * (size.height - 8),
        ),
    ];
    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      line.lineTo(point.dx, point.dy);
    }
    if (fill) {
      final area = Path.from(line)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(area, Paint()..color = color.withValues(alpha: .14));
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = fill ? 2.5 : 1.6
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(points.last, 3.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.values != values || old.color != color;
}

class _ReviewTile extends ConsumerWidget {
  const _ReviewTile({required this.data});

  final CockpitData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = WealthColors.of(context);
    final count = data.review.fold<int>(0, (sum, item) => sum + item.count);
    return _Tile(
      color: count == 0 ? null : colors.neutralSoft,
      semanticLabel: 'Zu prüfen: $count',
      onTap: count == 0 ? null : () => data.review.first.onOpen(ref),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Label('Zu prüfen', color: count == 0 ? null : colors.expense),
          const SizedBox(height: 6),
          Text(
            '$count',
            style: _number(
              context,
              30,
              color: count == 0 ? colors.muted : colors.expense,
            ),
          ),
          const SizedBox(height: 4),
          if (count == 0)
            Text('Alles erledigt', style: TextStyle(color: colors.muted))
          else
            for (final item in data.review.take(3))
              InkWell(
                onTap: () => item.onOpen(ref),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _SavingsTile extends StatelessWidget {
  const _SavingsTile({required this.data});

  final CockpitData data;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    final rate = data.savingsRate;
    return _Tile(
      color: colors.incomeSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Label('Sparquote'),
          const SizedBox(height: 6),
          Text(
            rate == null ? '–' : _percent(rate),
            style: _number(
              context,
              30,
              color: rate == null
                  ? colors.muted
                  : colors.amount(income: rate >= 0),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'diesen Monat',
            style: TextStyle(fontSize: 12, color: colors.muted),
          ),
        ],
      ),
    );
  }
}

class _CashflowTile extends ConsumerWidget {
  const _CashflowTile({required this.data});

  final CockpitData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = WealthColors.of(context);
    final months = data.cashflow;
    final peak = months.fold<double>(
      1,
      (max, m) => [max, m.income, m.expenses].reduce((a, b) => a > b ? a : b),
    );
    Widget legend(Color color, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, color: color),
        const SizedBox(width: 6),
        Text(text, style: TextStyle(fontSize: 12, color: colors.muted)),
      ],
    );
    return _Tile(
      onTap: () => selectShellDestination(ref, ShellPage.statistics),
      semanticLabel: 'Cashflow der letzten Monate',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: _Label('Cashflow 6 Monate')),
              legend(colors.income, 'Ein'),
              const SizedBox(width: 10),
              legend(colors.expense, 'Aus'),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 120,
            child: ref.watch(privacyModeProvider)
                ? Center(
                    child: Text(
                      'Ausgeblendet',
                      style: TextStyle(color: colors.muted),
                    ),
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final month in months)
                        Expanded(
                          child: Tooltip(
                            message:
                                '${month.label}\n'
                                'Einnahmen: ${money(month.income)}\n'
                                'Ausgaben: ${money(month.expenses)}\n'
                                'Saldo: ${money(month.income - month.expenses)}',
                            waitDuration: const Duration(milliseconds: 200),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Expanded(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        for (final (value, color) in [
                                          (month.income, colors.income),
                                          (month.expenses, colors.expense),
                                        ])
                                          Expanded(
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 1.5,
                                                  ),
                                              child: FractionallySizedBox(
                                                heightFactor: (value / peak)
                                                    .clamp(.02, 1),
                                                child: Container(
                                                  decoration: BoxDecoration(
                                                    color: color,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          5,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    month.label,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: colors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _DueTile extends ConsumerWidget {
  const _DueTile({required this.data, this.limit = 4});

  final CockpitData data;
  final int limit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = WealthColors.of(context);
    final style = DesignStyle.of(context);
    final items = data.due.take(limit).toList();
    return _Tile(
      color: colors.expenseSoft,
      onTap: () => openMore(ref, 'standingOrders'),
      semanticLabel: 'Als Nächstes fällig',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Label('Als Nächstes'),
          const SizedBox(height: 6),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'In den nächsten 30 Tagen nichts fällig',
                style: TextStyle(color: colors.muted),
              ),
            ),
          for (final (index, item) in items.indexed)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 9),
              decoration: BoxDecoration(
                border: index == items.length - 1
                    ? null
                    : Border(bottom: BorderSide(color: colors.border)),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 52,
                    child: Text(
                      _shortDate(item.date),
                      style: TextStyle(
                        fontFamily: style.numberFont,
                        fontSize: 12,
                        color: colors.muted,
                        fontFeatures: AppTheme.tabular,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _hidden(
                      ref,
                      '${item.income ? '+' : '−'} ${money(item.amount)}',
                    ),
                    style: TextStyle(
                      fontFamily: style.numberFont,
                      fontWeight: FontWeight.w700,
                      color: colors.amount(income: item.income),
                      fontFeatures: AppTheme.tabular,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _BudgetsTile extends ConsumerWidget {
  const _BudgetsTile({required this.data, this.limit = 4});

  final CockpitData data;
  final int limit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = WealthColors.of(context);
    final budgets = [...data.budgets]
      ..sort((a, b) => b.ratio.compareTo(a.ratio));
    return _Tile(
      onTap: () => openMore(ref, 'budgets'),
      semanticLabel: 'Budgets',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Label('Budgets'),
          const SizedBox(height: 8),
          if (budgets.isEmpty)
            Text(
              'Lege Budgets je Kategorie an, dann rechnet „Frei“ sie mit ein.',
              style: TextStyle(color: colors.muted, fontSize: 12),
            ),
          for (final progress in budgets.take(limit)) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    progress.budget.category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  _hidden(
                    ref,
                    '${money(progress.spent)} / ${money(progress.available)}',
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: progress.ratio > 1
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: progress.ratio > 1 ? colors.expense : colors.muted,
                    fontFeatures: AppTheme.tabular,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _Progress(
              value: progress.ratio,
              color: progress.ratio > 1
                  ? colors.expense
                  : progress.ratio >= .8
                  ? colors.warning
                  : colors.income,
              track: colors.neutralSoft,
              height: 7,
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

class _SecurityTile extends ConsumerWidget {
  const _SecurityTile({required this.data});

  final CockpitData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = WealthColors.of(context);
    final security = data.security;
    final ok = security.ok;
    final backup = security.lastBackup;
    String backupText() {
      if (security.backupFailed) return 'Letzte Sicherung fehlgeschlagen';
      if (backup == null) return 'Noch keine Sicherung';
      final local = backup.toLocal();
      final today = DateTime.now();
      final sameDay =
          local.year == today.year &&
          local.month == today.month &&
          local.day == today.day;
      final time =
          '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
      return sameDay
          ? 'Gesichert heute $time'
          : 'Gesichert am ${_shortDate(local)}';
    }

    final lines = [
      security.appLock
          ? (security.lockAfter == Duration.zero
                ? 'Sperre sofort'
                : 'Sperre nach ${lockDelayChoices[security.lockAfter] ?? '${security.lockAfter.inSeconds} s'}')
          : 'App-Sperre aus',
      backupText(),
      security.serverConnected ? 'Server verbunden' : 'Nur auf diesem Gerät',
    ];
    return _Tile(
      onTap: () => openMore(ref, 'settings'),
      semanticLabel: ok ? 'Sicherheit: alles in Ordnung' : 'Sicherheit prüfen',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: _Label('Sicherheit')),
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: ok ? colors.income : colors.warning,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                ok ? 'ok' : 'prüfen',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: ok ? colors.income : colors.warning,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(line, style: const TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }
}

class _RecentTile extends ConsumerWidget {
  const _RecentTile({required this.data, this.limit = 5});

  final CockpitData data;
  final int limit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = WealthColors.of(context);
    final style = DesignStyle.of(context);
    final items = data.recent.take(limit).toList();
    return _Tile(
      onTap: () => selectShellDestination(ref, ShellPage.household),
      semanticLabel: 'Letzte Buchungen',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Label('Letzte Buchungen'),
          const SizedBox(height: 6),
          if (items.isEmpty)
            Text('Noch keine Buchungen', style: TextStyle(color: colors.muted)),
          for (final entry in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Icon(
                      CategoryStyle.icon(entry.category) ??
                          (entry.isIncome
                              ? Icons.south_west_rounded
                              : Icons.north_east_rounded),
                      size: 18,
                      color: CategoryStyle.color(context, entry.category),
                    ),
                  ),
                  SizedBox(
                    width: 52,
                    child: Text(
                      _shortDate(entry.bookingDate),
                      style: TextStyle(
                        fontFamily: style.numberFont,
                        fontSize: 12,
                        color: colors.muted,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        text: entry.merchant.isNotEmpty
                            ? entry.merchant
                            : entry.category,
                        children: [
                          if (entry.merchant.isNotEmpty)
                            TextSpan(
                              text: ' · ${entry.category}',
                              style: TextStyle(color: colors.muted),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    _hidden(
                      ref,
                      '${entry.isIncome ? '+' : '−'} ${money(entry.amount)}',
                    ),
                    style: TextStyle(
                      fontFamily: style.numberFont,
                      fontWeight: FontWeight.w700,
                      color: colors.amount(income: entry.isIncome),
                      fontFeatures: AppTheme.tabular,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// One line that becomes a booking: "12,50 Bäcker bar".
class QuickEntryField extends ConsumerStatefulWidget {
  const QuickEntryField({super.key});

  @override
  ConsumerState<QuickEntryField> createState() => _QuickEntryFieldState();
}

class _QuickEntryFieldState extends ConsumerState<QuickEntryField> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  QuickEntry? _parse() => parseQuickBooking(ref, _controller.text);

  Future<void> _submit() async {
    final parsed = _parse();
    final messenger = ScaffoldMessenger.of(context);
    if (parsed == null) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Bitte mit Betrag beginnen, z. B. „12,50 Bäcker bar“'),
        ),
      );
      return;
    }
    if (!await bookQuickEntry(ref, messenger, parsed)) return;
    _controller.clear();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    final style = DesignStyle.of(context);
    final preview = _controller.text.trim().isEmpty ? null : _parse();
    final radius = BorderRadius.circular(style.radiusControl);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _controller,
          focusNode: _focus,
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            hintText: 'Was ist passiert? z. B. „12,50 Bäcker bar“',
            prefixIcon: Icon(Icons.add_rounded, color: colors.income),
            suffixIcon: IconButton(
              tooltip: 'Buchen',
              onPressed: _controller.text.trim().isEmpty ? null : _submit,
              icon: const Icon(Icons.keyboard_return_rounded),
            ),
            border: OutlineInputBorder(borderRadius: radius),
            enabledBorder: OutlineInputBorder(
              borderRadius: radius,
              borderSide: BorderSide(color: colors.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: radius,
              borderSide: BorderSide(color: colors.income, width: 2),
            ),
          ),
        ),
        if (preview != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
            child: Text(
              '→ ${money(preview.amount)} · ${preview.summary}'
              '${preview.categoryLearned ? ' (gelernt)' : ''}',
              style: TextStyle(fontSize: 12, color: colors.income),
            ),
          ),
      ],
    );
  }
}

// ─── Layouts ────────────────────────────────────────────────────────────────

/// One layout for phone and PC: the filled "Frei" tile first, soft
/// colored tiles for savings, open tasks and what is due.
class _CockpitLayout extends StatelessWidget {
  const _CockpitLayout({
    required this.data,
    required this.wide,
    this.hidden = const {},
  });

  final CockpitData data;
  final bool wide;
  final Set<String> hidden;

  List<(int, Widget)> _visible(List<(String, int, Widget)> tiles) => [
    for (final (key, span, tile) in tiles)
      if (!hidden.contains(key)) (span, tile),
  ];

  @override
  Widget build(BuildContext context) {
    if (!wide) {
      return _Grid(
        columns: 2,
        children: [
          (2, _FreeTile(data: data, large: false)),
          ..._visible([
            ('savings', 1, _SavingsTile(data: data)),
            ('review', 1, _ReviewTile(data: data)),
            ('quickEntry', 2, const QuickEntryField()),
            ('due', 2, _DueTile(data: data, limit: 3)),
            ('netWorth', 2, _NetWorthTile(data: data, chartHeight: 70)),
            ('emergency', 1, _EmergencyTile(data: data)),
            ('goal', 1, _GoalTile(data: data)),
            ('budgets', 2, _BudgetsTile(data: data, limit: 3)),
            ('security', 2, _SecurityTile(data: data)),
          ]),
        ],
      );
    }
    final lower = _visible([
      ('cashflow', 2, _CashflowTile(data: data)),
      ('due', 1, _DueTile(data: data)),
      ('budgets', 1, _BudgetsTile(data: data)),
      ('recent', 2, _RecentTile(data: data, limit: 4)),
      ('emergency', 1, _EmergencyTile(data: data)),
      ('goal', 1, _GoalTile(data: data)),
      ('security', 2, _SecurityTile(data: data)),
    ]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Grid(
          columns: 5,
          children: [
            (2, _FreeTile(data: data)),
            ..._visible([
              ('netWorth', 1, _NetWorthTile(data: data, chartHeight: 46)),
              ('savings', 1, _SavingsTile(data: data)),
              ('review', 1, _ReviewTile(data: data)),
            ]),
          ],
        ),
        if (!hidden.contains('quickEntry')) ...[
          const SizedBox(height: 14),
          const QuickEntryField(),
        ],
        if (lower.isNotEmpty) ...[
          const SizedBox(height: 14),
          _Grid(columns: 4, children: lower),
        ],
      ],
    );
  }
}

/// Notgroschen: how many months of spending the available money covers.
class _EmergencyTile extends ConsumerWidget {
  const _EmergencyTile({required this.data});

  final CockpitData data;

  /// Commonly advised: three to six months of spending in reserve.
  static const _target = 6.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = WealthColors.of(context);
    final months = emergencyMonths(
      liquid: data.liquid,
      averageMonthlyExpenses: data.averageExpenses,
    );
    final color = months == null
        ? colors.muted
        : months >= _target
        ? colors.income
        : months >= 3
        ? colors.warning
        : colors.expense;
    return _Tile(
      semanticLabel: 'Notgroschen',
      onTap: () => selectShellDestination(ref, ShellPage.assets),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Label('Notgroschen'),
          const SizedBox(height: 6),
          Text(
            months == null
                ? '–'
                : '${germanNumber(months, months < 10 ? 1 : 0)} Mon.',
            style: _number(context, 30, color: color),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 6,
            child: _Progress(
              value: ((months ?? 0) / _target).clamp(0, 1),
              color: color,
              track: colors.neutralSoft,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            months == null
                ? 'Noch keine Ausgaben zum Vergleich'
                : months >= _target
                ? 'Gut abgesichert'
                : months >= 3
                ? 'Ziel: 6 Monate'
                : 'Unter 3 Monaten Ausgaben',
            style: TextStyle(fontSize: 12, color: colors.muted),
          ),
        ],
      ),
    );
  }
}

/// Vermögensziel: when net worth reaches a goal the user sets.
class _GoalTile extends ConsumerStatefulWidget {
  const _GoalTile({required this.data});

  final CockpitData data;

  @override
  ConsumerState<_GoalTile> createState() => _GoalTileState();
}

class _GoalTileState extends ConsumerState<_GoalTile> {
  double? _goal;
  double _return = .05;
  String? _loadedFor;

  String _key(String userId, String name) => 'cockpit.$name.$userId';

  Future<void> _load(String userId) async {
    final preferences = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _goal = preferences.getDouble(_key(userId, 'netWorthGoal'));
      _return = preferences.getDouble(_key(userId, 'goalReturn')) ?? .05;
    });
  }

  Future<void> _edit() async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    final goalField = TextEditingController(
      text: _goal == null ? '' : germanNumber(_goal!, 0),
    );
    final returnField = TextEditingController(
      text: germanNumber(_return * 100, 1),
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Vermögensziel'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: goalField,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Ziel',
                suffixText: '€',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: returnField,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Erwartete Rendite pro Jahr',
                suffixText: '%',
                helperText: 'Für die Prognose, z. B. 5 %',
              ),
            ),
          ],
        ),
        actions: [
          if (_goal != null)
            TextButton(
              onPressed: () {
                goalField.text = '';
                Navigator.pop(context, true);
              },
              child: const Text('Ziel entfernen'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    final goal = parseMoney(goalField.text);
    final yearly = parseAmount(returnField.text);
    disposeAfterClose(goalField);
    disposeAfterClose(returnField);
    if (saved != true) return;
    final preferences = await SharedPreferences.getInstance();
    if (goal == null || goal <= 0) {
      await preferences.remove(_key(userId, 'netWorthGoal'));
    } else {
      await preferences.setDouble(_key(userId, 'netWorthGoal'), goal);
    }
    if (yearly != null && yearly > -50 && yearly < 50) {
      await preferences.setDouble(_key(userId, 'goalReturn'), yearly / 100);
    }
    if (mounted) await _load(userId);
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(currentUserIdProvider);
    if (userId != null && userId != _loadedFor) {
      _loadedFor = userId;
      _load(userId);
    }
    final colors = WealthColors.of(context);
    final data = widget.data;
    final goal = _goal;
    if (goal == null) {
      return _Tile(
        semanticLabel: 'Vermögensziel festlegen',
        onTap: _edit,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _Label('Vermögensziel'),
            const SizedBox(height: 10),
            Icon(Icons.flag_outlined, color: colors.muted, size: 28),
            const SizedBox(height: 6),
            Text(
              'Ziel festlegen und sehen, wann du es erreichst',
              style: TextStyle(fontSize: 12, color: colors.muted),
            ),
          ],
        ),
      );
    }
    final months = monthsToGoal(
      current: data.netWorth,
      goal: goal,
      monthlySaving: data.monthlySaving,
      annualReturn: _return,
    );
    if (months == 0) {
      final userId = ref.read(currentUserIdProvider);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          celebrateOnce(
            context,
            key: 'netWorthGoal.$userId.${goal.round()}',
            message: 'Vermögensziel ${money(goal)} erreicht!',
          );
        }
      });
    }
    final now = DateTime.now();
    final reachedAt = months == null
        ? null
        : DateTime(now.year, now.month + months);
    return _Tile(
      semanticLabel: 'Vermögensziel',
      onTap: _edit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Label('Ziel ${_hidden(ref, money(goal))}'),
          const SizedBox(height: 6),
          Text(
            months == 0
                ? 'Erreicht'
                : reachedAt == null
                ? 'Offen'
                : '${monthNames[reachedAt.month - 1].substring(0, 3)} '
                      '${reachedAt.year}',
            style: _number(
              context,
              30,
              color: months == 0 ? colors.income : null,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 6,
            child: _Progress(
              value: (data.netWorth / goal).clamp(0, 1),
              color: colors.income,
              track: colors.neutralSoft,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            months == 0
                ? 'Glückwunsch!'
                : reachedAt == null
                ? 'Mit der heutigen Sparrate nicht erreichbar'
                : 'in ${_durationLabel(months!)}, '
                      '${germanNumber(_return * 100, 1)} % Rendite',
            style: TextStyle(fontSize: 12, color: colors.muted),
          ),
        ],
      ),
    );
  }
}

String _durationLabel(int months) {
  if (months < 12) return months == 1 ? '1 Monat' : '$months Monaten';
  final years = months / 12;
  return '${germanNumber(years, years < 10 ? 1 : 0)} Jahren';
}
