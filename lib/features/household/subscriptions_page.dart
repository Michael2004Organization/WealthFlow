import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/subscriptions.dart';

import '../../app/app_theme.dart';
import '../../core/providers.dart';
import '../../core/widgets/common_widgets.dart';

/// Recurring expenses found in the bookings, for the Abo-Radar.
final subscriptionsProvider = Provider<List<DetectedSubscription>>((ref) {
  final entries =
      ref.watch(ledgerEntriesProvider).valueOrNull ?? const <LedgerEntry>[];
  return detectSubscriptions(entries, today: DateTime.now());
});

/// Price increases of the last two months, for "Zu prüfen".
List<DetectedSubscription> recentPriceIncreases(
  List<DetectedSubscription> subscriptions,
  DateTime today,
) => [
  for (final item in subscriptions)
    if (item.priceChange > 0 &&
        item.changedOn != null &&
        today.difference(item.changedOn!).inDays <= 62)
      item,
];

/// Abo-Radar: what runs regularly, what it costs per year, what got dearer.
class SubscriptionsPage extends ConsumerWidget {
  const SubscriptionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = WealthColors.of(context);
    final items = ref.watch(subscriptionsProvider);
    final yearly = items.fold<double>(0, (sum, item) => sum + item.yearly);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(title: 'Abos & Verträge'),
              if (items.isEmpty)
                const Expanded(
                  child: EmptyState(
                    icon: Icons.autorenew_rounded,
                    title: 'Noch nichts Regelmäßiges erkannt',
                    message:
                        'Sobald dieselbe Ausgabe beim selben Händler drei '
                        'Monate in Folge (oder jährlich zweimal) gebucht ist, '
                        'erscheint sie hier – mit Jahreskosten und '
                        'Preiserhöhungen.',
                  ),
                )
              else ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Wrap(
                      spacing: 32,
                      runSpacing: 12,
                      children: [
                        _Figure('Pro Jahr', money(yearly)),
                        _Figure('Pro Monat', money(yearly / 12)),
                        _Figure('Verträge', '${items.length}'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Erkannt an gleichen Beträgen beim selben Händler im '
                  'festen Rhythmus. Lebensmittel und Tanken schwanken zu '
                  'stark und bleiben draußen.',
                  style: TextStyle(color: colors.muted, fontSize: 12),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) =>
                        _SubscriptionTile(item: items[index]),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Eyebrow(label),
      const SizedBox(height: 4),
      Text(
        value,
        style: Theme.of(
          context,
        ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      ),
    ],
  );
}

class _SubscriptionTile extends StatelessWidget {
  const _SubscriptionTile({required this.item});

  final DetectedSubscription item;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    final change = item.priceChange;
    return Card(
      child: ListTile(
        leading: IconTile(
          icon: Icons.autorenew_rounded,
          background: colors.expenseSoft,
          foreground: colors.expense,
        ),
        title: Text(
          item.merchant,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          [
            '${money(item.amount)} ${item.rhythm}',
            if (item.category.isNotEmpty) item.category,
            'nächste ca. ${shortDate(item.nextDate)}',
            if (change.abs() >= .005 && item.changedOn != null)
              '${change > 0 ? 'teurer' : 'günstiger'} seit '
                  '${shortDate(item.changedOn!)}: '
                  '${change > 0 ? '+' : '−'}${money(change.abs())}',
          ].join(' · '),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              money(item.yearly),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            Text(
              'pro Jahr',
              style: TextStyle(fontSize: 11, color: colors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
