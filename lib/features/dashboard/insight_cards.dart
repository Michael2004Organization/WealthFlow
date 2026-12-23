import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wealthflow_core/database/app_database.dart'
    show dividendReceiptId;
import 'package:wealthflow_core/finance/allowance_harvest.dart';
import 'package:wealthflow_core/finance/dividend_projection.dart';
import 'package:wealthflow_core/finance/month_review.dart';

import '../../core/category_style.dart';
import '../../app/app_theme.dart';
import '../../core/providers.dart';
import '../../core/widgets/common_widgets.dart';
import '../finance/dividend_prompt.dart';

/// Cards below the cockpit that appear when they have something to say:
/// the review of last month, this month's dividends and the allowance at
/// the end of the year. Each can be closed until it has news again.

String _dismissKey(String userId, String card) => 'insights.$card.$userId';

/// The last closed "edition" per card, e.g. "2026-11" for the review.
final _dismissedProvider = FutureProvider.family<String?, String>((
  ref,
  card,
) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return null;
  final preferences = await SharedPreferences.getInstance();
  return preferences.getString(_dismissKey(userId, card));
});

Future<void> _dismiss(WidgetRef ref, String card, String edition) async {
  final userId = ref.read(currentUserIdProvider);
  if (userId == null) return;
  final preferences = await SharedPreferences.getInstance();
  await preferences.setString(_dismissKey(userId, card), edition);
  ref.invalidate(_dismissedProvider(card));
}

bool _closed(WidgetRef ref, String card, String edition) =>
    ref.watch(_dismissedProvider(card)).valueOrNull == edition;

class _InsightCard extends StatelessWidget {
  const _InsightCard({
    required this.icon,
    required this.title,
    required this.children,
    this.onClose,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 8, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconTile(
                  icon: icon,
                  background: colors.incomeSoft,
                  foreground: colors.income,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (onClose != null)
                  IconButton(
                    tooltip: 'Ausblenden',
                    onPressed: onClose,
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(
    this.label,
    this.value, {
    this.color,
    this.bold = false,
    this.leading,
  });

  final String label;
  final String value;
  final Color? color;
  final bool bold;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 8)],
        Expanded(child: Text(label, overflow: TextOverflow.ellipsis)),
        const SizedBox(width: 12),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

/// Monatsrückblick: shown during the first week of a month for the one
/// before.
class MonthReviewCard extends ConsumerWidget {
  const MonthReviewCard({required this.review, super.key});

  final MonthReview review;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final edition = '${review.month.year}-${review.month.month}';
    if (_closed(ref, 'monthReview', edition)) return const SizedBox.shrink();
    if (review.income == 0 && review.expenses == 0) {
      return const SizedBox.shrink();
    }
    final colors = WealthColors.of(context);
    final rate = review.savingsRate;
    final before = review.previousSavingsRate;
    String percent(double value) => '${germanNumber(value * 100, 0)} %';
    return _InsightCard(
      icon: Icons.insights_rounded,
      title: 'Rückblick ${monthNames[review.month.month - 1]}',
      onClose: () => _dismiss(ref, 'monthReview', edition),
      children: [
        _Line('Einnahmen', money(review.income), color: colors.income),
        _Line('Ausgaben', money(review.expenses), color: colors.expense),
        _Line(
          review.saved >= 0 ? 'Gespart' : 'Mehr ausgegeben',
          money(review.saved.abs()),
          bold: true,
        ),
        if (rate != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              before == null
                  ? 'Sparquote ${percent(rate)}'
                  : rate >= before
                  ? 'Sparquote ${percent(rate)} – besser als im Vormonat '
                        '(${percent(before)}) 👍'
                  : 'Sparquote ${percent(rate)} – im Vormonat waren es '
                        '${percent(before)}',
              style: TextStyle(color: colors.muted),
            ),
          ),
        if (review.topCategories.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            'Größte Ausgaben',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          for (final item in review.topCategories) ...[
            _Line(
              item.category,
              money(item.amount),
              leading: Icon(
                CategoryStyle.icon(item.category) ?? Icons.label_outline,
                size: 18,
                color: CategoryStyle.color(context, item.category),
              ),
            ),
            // Share of all expenses, in the category's colour.
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: review.expenses <= 0
                    ? 0
                    : (item.amount / review.expenses).clamp(0, 1),
                minHeight: 4,
                color: CategoryStyle.color(context, item.category),
                backgroundColor: colors.neutralSoft,
              ),
            ),
          ],
        ],
      ],
    );
  }
}

/// Dividends of the current month: what came, what is still expected and
/// the monthly goal.
class DividendsThisMonthCard extends ConsumerWidget {
  const DividendsThisMonthCard({
    required this.payments,
    required this.received,
    required this.today,
    super.key,
  });

  /// Projected payouts of this month.
  final List<ProjectedDividend> payments;

  /// Receipt ids already confirmed or skipped.
  final Set<String> received;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (payments.isEmpty) return const SizedBox.shrink();
    final colors = WealthColors.of(context);
    final total = payments.fold<double>(0, (sum, p) => sum + p.tax.net);
    final goal = ref.watch(dividendGoalProvider).valueOrNull;
    final sorted = [...payments]..sort((a, b) => a.date.compareTo(b.date));
    return _InsightCard(
      icon: Icons.payments_outlined,
      title: 'Dividenden im ${monthNames[today.month - 1]}',
      children: [
        for (final payment in sorted.take(5))
          _Line(
            '${payment.paymentDateKnown ? shortDate(payment.date) : 'im ${monthNames[payment.date.month - 1]}'}'
            ' · ${payment.investment.name}'
            '${received.contains(dividendReceiptId(payment.investment.id, payment.date)) ? ' ✓' : ''}',
            money(payment.tax.net, currency: payment.accountCurrency),
          ),
        if (sorted.length > 5)
          Text(
            '+ ${sorted.length - 5} weitere',
            style: TextStyle(color: colors.muted, fontSize: 12),
          ),
        const Divider(height: 16),
        _Line(
          goal == null
              ? 'Zusammen nach Steuern'
              : 'Zusammen · Ziel ${money(goal)} im Monat',
          money(total),
          bold: true,
          color: colors.income,
        ),
        if (goal != null && goal > 0) ...[
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (total / goal).clamp(0.0, 1.0),
              minHeight: 6,
              color: colors.income,
              backgroundColor: colors.incomeSoft,
            ),
          ),
        ],
      ],
    );
  }
}

/// Freibetrag: in November and December, which gains could still be
/// realized tax-free this year.
class AllowanceHarvestCard extends ConsumerWidget {
  const AllowanceHarvestCard({
    required this.remaining,
    required this.candidates,
    required this.today,
    super.key,
  });

  final double remaining;
  final List<HarvestCandidate> candidates;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final edition = '${today.year}';
    if (today.month < 11 ||
        remaining < 50 ||
        candidates.isEmpty ||
        _closed(ref, 'allowanceHarvest', edition)) {
      return const SizedBox.shrink();
    }
    final colors = WealthColors.of(context);
    return _InsightCard(
      icon: Icons.savings_outlined,
      title: 'Noch ${money(remaining)} Freibetrag bis 31.12.',
      onClose: () => _dismiss(ref, 'allowanceHarvest', edition),
      children: [
        Text(
          'Gewinne bis zu dieser Höhe sind dieses Jahr steuerfrei. Verkaufen '
          'und gleich wieder kaufen sichert sie: der höhere Einstand senkt '
          'spätere Steuern. Kosten und Kursschwankung bedenken.',
          style: TextStyle(color: colors.muted, fontSize: 12),
        ),
        const SizedBox(height: 8),
        for (final item in candidates.take(3))
          _Line(
            '${item.investment.name} · ${quantityText(double.parse(item.shares.toStringAsFixed(4)))} Stück',
            '${money(item.taxableGain)} steuerfrei',
            color: colors.income,
          ),
      ],
    );
  }
}
