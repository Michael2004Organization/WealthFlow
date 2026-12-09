import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wealthflow_core/database/app_database.dart';

import '../../app/app_theme.dart';
import '../../core/providers.dart';
import '../../core/widgets/common_widgets.dart';
import '../../core/widgets/save_feedback.dart';

/// Bookings deleted in the last 30 days, ready to be restored.
class TrashPage extends ConsumerWidget {
  const TrashPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final deleted = ref.watch(deletedLedgerEntriesProvider);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(title: 'Papierkorb'),
              Text(
                'Gelöschte Buchungen bleiben ${trashRetention.inDays} Tage '
                'hier, gelöschte Wertpapiere und Wertgegenstände bis du sie '
                'wiederherstellst. Kontostände werden dabei wieder angepasst; '
                'Umbuchungen kommen mit beiden Seiten zurück.',
                style: TextStyle(color: WealthColors.of(context).muted),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: deleted.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (error, _) => LoadErrorMessage(
                    'Papierkorb konnte nicht geladen werden',
                    error: error,
                  ),
                  data: (items) {
                    final bookings = _oneLegPerTransfer(items);
                    final investments = [
                      for (final item
                          in ref.watch(allInvestmentsProvider).valueOrNull ??
                              const <Investment>[])
                        if (item.deletedAt != null && item.quantity > 0) item,
                    ];
                    final assets = [
                      for (final item
                          in ref.watch(allPhysicalAssetsProvider).valueOrNull ??
                              const <PhysicalAsset>[])
                        if (item.deletedAt != null && item.weightGrams > 0)
                          item,
                    ];
                    if (bookings.isEmpty &&
                        investments.isEmpty &&
                        assets.isEmpty) {
                      return const EmptyState(
                        icon: Icons.delete_outline_rounded,
                        title: 'Papierkorb ist leer',
                        message:
                            'Hier landen Buchungen, Wertpapiere und '
                            'Wertgegenstände, die du löschst.',
                      );
                    }
                    return ListView(
                      children: [
                        if (investments.isNotEmpty || assets.isNotEmpty) ...[
                          const SectionTitle('Depot'),
                          for (final item in investments)
                            _RestoreTile(
                              icon: Icons.candlestick_chart_rounded,
                              title: item.name,
                              subtitle:
                                  '${quantityText(item.quantity)} Stück · '
                                  '${item.assetType}',
                              restore: (database, userId) =>
                                  database.restoreInvestment(item.id, userId),
                            ),
                          for (final item in assets)
                            _RestoreTile(
                              icon: Icons.diamond_outlined,
                              title: item.name,
                              subtitle: 'Wertgegenstand',
                              restore: (database, userId) => database
                                  .restorePhysicalAsset(item.id, userId),
                            ),
                          const SizedBox(height: 16),
                        ],
                        if (bookings.isNotEmpty) ...[
                          const SectionTitle('Buchungen'),
                          for (final entry in bookings)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _TrashTile(entry: entry),
                            ),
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
}

/// A transfer is deleted with both legs; show it once.
List<LedgerEntry> _oneLegPerTransfer(List<LedgerEntry> entries) {
  final seen = <String>{};
  return [
    for (final entry in entries)
      if (!(entry.sourceType == 'transfer' || entry.sourceType == 'saving') ||
          entry.sourceId.isEmpty ||
          seen.add(entry.sourceId))
        entry,
  ];
}

class _TrashTile extends ConsumerWidget {
  const _TrashTile({required this.entry});

  final LedgerEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = WealthColors.of(context);
    final title = entry.merchant.isNotEmpty ? entry.merchant : entry.category;
    final deletedAt = entry.deletedAt?.toLocal();
    final linked =
        entry.sourceType == 'transfer' || entry.sourceType == 'saving';
    return Card(
      child: ListTile(
        leading: IconTile(
          icon: entry.isIncome
              ? Icons.south_west_rounded
              : linked
              ? Icons.swap_horiz_rounded
              : Icons.north_east_rounded,
          background: entry.isIncome ? colors.incomeSoft : colors.expenseSoft,
          foreground: entry.isIncome ? colors.income : colors.expense,
        ),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '${linked ? 'Umbuchung' : entry.category} · '
          '${shortDate(entry.bookingDate)}'
          '${deletedAt == null ? '' : ' · gelöscht am ${shortDate(deletedAt)}'}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${entry.isIncome ? '+' : '−'}${money(entry.amount)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            IconButton(
              tooltip: 'Wiederherstellen',
              icon: const Icon(Icons.restore_from_trash_rounded),
              onPressed: () => _restore(context, ref),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _restore(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final done = await saveWithFeedback(
      context,
      () => ref.read(databaseProvider).restoreFromTrash(entry),
      failure: 'Wiederherstellen fehlgeschlagen',
      source: 'Papierkorb',
    );
    if (done) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Buchung wiederhergestellt')),
      );
    }
  }
}

/// A deleted position or valuable with a restore button.
class _RestoreTile extends ConsumerWidget {
  const _RestoreTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.restore,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Future<void> Function(AppDatabase database, String userId) restore;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      leading: IconTile(icon: icon),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle),
      trailing: IconButton(
        tooltip: 'Wiederherstellen',
        icon: const Icon(Icons.restore_from_trash_rounded),
        onPressed: () async {
          final userId = ref.read(currentUserIdProvider);
          if (userId == null) return;
          final messenger = ScaffoldMessenger.of(context);
          final done = await saveWithFeedback(
            context,
            () => restore(ref.read(databaseProvider), userId),
            failure: 'Wiederherstellen fehlgeschlagen',
            source: 'Papierkorb',
          );
          if (done) {
            messenger.showSnackBar(
              SnackBar(content: Text('$title wiederhergestellt')),
            );
          }
        },
      ),
    ),
  );
}
