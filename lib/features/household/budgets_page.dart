import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/amount_input.dart';
import 'package:wealthflow_core/finance/category_budget.dart';

import '../../app/app_theme.dart';
import '../../core/providers.dart';
import '../../core/category_style.dart';
import '../../core/widgets/bento.dart';
import '../../core/widgets/common_widgets.dart';
import '../../core/widgets/save_feedback.dart';

class BudgetsPage extends ConsumerStatefulWidget {
  const BudgetsPage({super.key});

  @override
  ConsumerState<BudgetsPage> createState() => _BudgetsPageState();
}

class _BudgetsPageState extends ConsumerState<BudgetsPage> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  Widget build(BuildContext context) {
    final budgets = ref.watch(categoryBudgetsProvider);
    final entries =
        ref.watch(ledgerEntriesProvider).valueOrNull ?? const <LedgerEntry>[];
    final now = DateTime.now();
    final current = DateTime(now.year, now.month);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Budgets',
                action: FilledButton.icon(
                  onPressed: () => showBudgetEditor(context, ref),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Budget'),
                ),
              ),
              Expanded(
                child: budgets.when(
                  loading: () => const LoadingPlaceholder(),
                  error: (error, _) => LoadErrorMessage(
                    'Budgets konnten nicht geladen werden',
                    error: error,
                  ),
                  data: (items) {
                    if (items.isEmpty) {
                      return EmptyState(
                        icon: Icons.donut_large_rounded,
                        title: 'Noch keine Budgets',
                        message:
                            'Lege fest, wie viel du im Monat zum Beispiel '
                            'für Lebensmittel oder Freizeit ausgeben '
                            'möchtest. Ab 80 % wird der Balken orange.',
                        action: FilledButton.icon(
                          onPressed: () => showBudgetEditor(context, ref),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Budget festlegen'),
                        ),
                      );
                    }
                    final progress = buildBudgetProgress(
                      items,
                      entries,
                      _month,
                    );
                    return MonthSwipe(
                      onPrevious: () => setState(
                        () => _month = DateTime(_month.year, _month.month - 1),
                      ),
                      onNext: _month.isBefore(current)
                          ? () => setState(
                              () => _month = DateTime(
                                _month.year,
                                _month.month + 1,
                              ),
                            )
                          : null,
                      child: ListView(
                        children: [
                          Row(
                            children: [
                              IconButton(
                                tooltip: 'Vormonat',
                                onPressed: () => setState(
                                  () => _month = DateTime(
                                    _month.year,
                                    _month.month - 1,
                                  ),
                                ),
                                icon: const Icon(Icons.chevron_left_rounded),
                              ),
                              Expanded(
                                child: Text(
                                  monthLabel(_month),
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Nächster Monat',
                                onPressed: _month.isBefore(current)
                                    ? () => setState(
                                        () => _month = DateTime(
                                          _month.year,
                                          _month.month + 1,
                                        ),
                                      )
                                    : null,
                                icon: const Icon(Icons.chevron_right_rounded),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (progress.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                'In diesem Monat galt noch kein Budget.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: WealthColors.of(context).muted,
                                ),
                              ),
                            )
                          else ...[
                            _MonthSummary(
                              progress: progress,
                              finished: _month.isBefore(current),
                              month: _month,
                            ),
                            const SizedBox(height: 14),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final width = constraints.maxWidth < 700
                                    ? constraints.maxWidth
                                    : (constraints.maxWidth - 14) / 2;
                                return Wrap(
                                  spacing: 14,
                                  runSpacing: 14,
                                  children: [
                                    for (final item in progress)
                                      SizedBox(
                                        width: width,
                                        child: BentoCard(
                                          flush: true,
                                          child: BudgetBar(
                                            progress: item,
                                            showIcon: true,
                                            onTap: () => showBudgetEditor(
                                              context,
                                              ref,
                                              budget: item.budget,
                                            ),
                                            onDelete: () =>
                                                _delete(item.budget),
                                          ),
                                        ),
                                      ),
                                  ],
                                );
                              },
                            ),
                          ],
                        ],
                      ),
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

  Future<void> _delete(CategoryBudget budget) async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    final confirmed = await confirmDelete(
      context,
      title: 'Budget löschen?',
      message:
          'Das Budget für ${budget.category} wird entfernt. Buchungen '
          'bleiben unverändert.',
    );
    if (!confirmed || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final database = ref.read(databaseProvider);
    final deleted = await saveWithFeedback(
      context,
      () => database.deleteCategoryBudget(budget.id, userId),
      failure: 'Löschen fehlgeschlagen',
      source: 'Budget löschen',
    );
    if (deleted) {
      showDeletedWithUndo(
        messenger,
        'Budget gelöscht',
        () => database.restoreCategoryBudget(budget.id, userId),
      );
    }
  }
}

/// Total of all budgets, and for a finished month how many were kept.
class _MonthSummary extends StatelessWidget {
  const _MonthSummary({
    required this.progress,
    required this.finished,
    required this.month,
  });

  final List<BudgetProgress> progress;
  final bool finished;
  final DateTime month;

  @override
  Widget build(BuildContext context) {
    final spent = progress.fold(0.0, (sum, item) => sum + item.spent);
    final available = progress.fold(0.0, (sum, item) => sum + item.available);
    final kept = progress
        .where((item) => item.state != BudgetState.over)
        .length;
    final now = DateTime.now();
    final lastMonth = DateTime(now.year, now.month - 1);
    // Only for the month that just ended, not when browsing old months.
    if (finished &&
        month.year == lastMonth.year &&
        month.month == lastMonth.month &&
        progress.isNotEmpty &&
        kept == progress.length) {
      final userId = progress.first.budget.userId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          celebrateOnce(
            context,
            key: 'budgetsKept.$userId.${month.year}-${month.month}',
            message: 'Alle Budgets im ${monthLabel(month)} eingehalten!',
          );
        }
      });
    }
    final over = progress
        .where((item) => item.state == BudgetState.over)
        .length;
    final warning = progress
        .where((item) => item.state == BudgetState.warning)
        .length;
    return HeroWithStats(
      hero: HeroTile(
        label:
            '${finished ? 'Rückblick' : 'Alle Budgets'} · ${monthLabel(month)}',
        value: money(spent),
        children: [
          HeroNote('von ${money(available)} ausgegeben'),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: available <= 0 ? 0 : (spent / available).clamp(0.0, 1.0),
              minHeight: 8,
              color: Colors.white,
              backgroundColor: Colors.white.withValues(alpha: .2),
            ),
          ),
        ],
      ),
      stats: [
        StatTile(
          label: spent <= available ? 'Noch frei' : 'Über dem Plan',
          value: money((available - spent).abs()),
          sub: available <= 0
              ? null
              : '${(spent / available * 100).round()} % verbraucht',
          tone: spent <= available ? BentoTone.mint : BentoTone.peach,
        ),
        StatTile(
          label: 'Eingehalten',
          value: '$kept von ${progress.length}',
          sub: finished ? 'Monat abgeschlossen' : 'bisher im Rahmen',
          tone: finished && kept == progress.length
              ? BentoTone.mint
              : BentoTone.plain,
        ),
        StatTile(
          label: 'Knapp',
          value: '$warning',
          sub: 'ab 80 % verbraucht',
          tone: warning > 0 ? BentoTone.peach : BentoTone.plain,
        ),
        StatTile(
          label: 'Überzogen',
          value: '$over',
          sub: over == 0 ? 'alles im Plan' : 'über 100 %',
          tone: over > 0 ? BentoTone.peach : BentoTone.plain,
        ),
      ],
    );
  }
}

/// One budget: "212 € von 450 €", a bar that turns orange from 80 % and
/// red above 100 %, and what is left or how far it is exceeded.
class BudgetBar extends StatelessWidget {
  const BudgetBar({
    required this.progress,
    this.onTap,
    this.onDelete,
    this.dense = false,
    this.showIcon = false,
    super.key,
  });

  final BudgetProgress progress;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;
  final bool dense;

  /// The category's symbol in its colour, before the name.
  final bool showIcon;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    final color = switch (progress.state) {
      BudgetState.over => colors.expense,
      BudgetState.warning => colors.warning,
      BudgetState.ok => Theme.of(context).colorScheme.primary,
    };
    final left = progress.left;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusControl),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          dense ? 0 : 20,
          dense ? 6 : 10,
          dense || onDelete == null ? (dense ? 0 : 20) : 4,
          dense ? 6 : 10,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (showIcon) ...[
                  IconTile(
                    size: 32,
                    icon:
                        CategoryStyle.icon(progress.budget.category) ??
                        Icons.donut_large_rounded,
                    background: CategoryStyle.color(
                      context,
                      progress.budget.category,
                    ),
                    foreground: Colors.white,
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    progress.budget.category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  '${money(progress.spent)} von ${money(progress.available)}',
                  style: TextStyle(fontSize: 12, color: colors.muted),
                ),
                if (onDelete != null && !dense)
                  PopupMenuButton<String>(
                    onSelected: (value) =>
                        value == 'edit' ? onTap?.call() : onDelete!(),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Bearbeiten')),
                      PopupMenuItem(value: 'delete', child: Text('Löschen')),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress.ratio.clamp(0, 1).toDouble(),
                minHeight: 8,
                backgroundColor: colors.neutralSoft,
                color: color,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              [
                left >= 0 ? '${money(left)} frei' : '${money(-left)} drüber',
                if (progress.carried > 0)
                  'inkl. ${money(progress.carried)} aus Vormonaten',
              ].join(' · '),
              style: TextStyle(
                fontSize: 12,
                color: left < 0 ? colors.expense : colors.muted,
                fontWeight: left < 0 ? FontWeight.w600 : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showBudgetEditor(
  BuildContext context,
  WidgetRef ref, {
  CategoryBudget? budget,
}) async {
  final userId = ref.read(currentUserIdProvider);
  if (userId == null) return;
  final entries = await ref.read(ledgerEntriesProvider.future);
  final budgets = await ref.read(categoryBudgetsProvider.future);
  if (!context.mounted) return;
  // Categories used for expenses, most used first.
  final counts = <String, int>{};
  for (final entry in entries) {
    if (entry.isIncome ||
        entry.category.isEmpty ||
        entry.sourceType == 'transfer' ||
        entry.sourceType == 'saving') {
      continue;
    }
    counts.update(entry.category, (count) => count + 1, ifAbsent: () => 1);
  }
  final taken = {
    for (final item in budgets)
      if (item.id != budget?.id) item.category,
  };
  final suggestions =
      counts.keys.where((category) => !taken.contains(category)).toList()
        ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  final result = await showDialog<CategoryBudgetInput>(
    context: context,
    builder: (_) => _BudgetEditor(
      userId: userId,
      budget: budget,
      suggestions: suggestions,
      averages: {
        for (final category in suggestions.take(12))
          category: _monthlyAverage(entries, category),
      },
    ),
  );
  if (result == null || !context.mounted) return;
  await saveWithFeedback(
    context,
    () => ref.read(databaseProvider).saveCategoryBudget(result),
    failure: 'Budget nicht gespeichert',
    source: 'Budget speichern',
  );
}

/// Average monthly spending of [category] over the last three full months.
double _monthlyAverage(List<LedgerEntry> entries, String category) {
  final now = DateTime.now();
  final from = DateTime(now.year, now.month - 3);
  final to = DateTime(now.year, now.month);
  final byMonth = expensesByMonthAndCategory(entries);
  var total = 0.0;
  for (final MapEntry(key: month, value: categories) in byMonth.entries) {
    if (!month.isBefore(from) && month.isBefore(to)) {
      total += categories[category] ?? 0;
    }
  }
  return total / 3;
}

class _BudgetEditor extends StatefulWidget {
  const _BudgetEditor({
    required this.userId,
    required this.budget,
    required this.suggestions,
    required this.averages,
  });

  final String userId;
  final CategoryBudget? budget;
  final List<String> suggestions;
  final Map<String, double> averages;

  @override
  State<_BudgetEditor> createState() => _BudgetEditorState();
}

class _BudgetEditorState extends State<_BudgetEditor> {
  final _formKey = GlobalKey<FormState>();
  late final _category = TextEditingController(
    text: widget.budget?.category ?? '',
  );
  late final _limit = TextEditingController(
    text: widget.budget == null
        ? ''
        : formatAmountInput(widget.budget!.monthlyLimit),
  );
  late bool _carryOver = widget.budget?.carryOver ?? false;

  @override
  void dispose() {
    _category.dispose();
    _limit.dispose();
    super.dispose();
  }

  void _pick(String category) {
    setState(() => _category.text = category);
    final average = widget.averages[category] ?? 0;
    if (_limit.text.trim().isEmpty && average > 0) {
      // A round suggestion just above what the category usually costs.
      _limit.text = formatAmountInput((average / 10).ceil() * 10.0);
    }
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final now = DateTime.now();
    Navigator.pop(
      context,
      CategoryBudgetInput(
        id: widget.budget?.id ?? const Uuid().v4(),
        userId: widget.userId,
        category: _category.text.trim(),
        monthlyLimit: parseMoney(_limit.text) ?? 0,
        carryOver: _carryOver,
        startMonth: DateTime(now.year, now.month),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = _category.text.trim();
    final average = widget.averages[current];
    return AlertDialog(
      title: Text(
        widget.budget == null ? 'Budget festlegen' : 'Budget bearbeiten',
      ),
      content: SizedBox(
        width: (MediaQuery.sizeOf(context).width - 64).clamp(280, 480),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _category,
                  autofocus: widget.budget == null,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Kategorie *',
                    prefixIcon: Icon(Icons.sell_outlined),
                  ),
                  validator: (value) => (value?.trim().isEmpty ?? true)
                      ? 'Bitte eine Kategorie wählen.'
                      : null,
                ),
                if (widget.suggestions.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final category in widget.suggestions.take(8))
                        ChoiceChip(
                          label: Text(category),
                          selected: current == category,
                          showCheckmark: false,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => _pick(category),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('budget-limit'),
                  controller: _limit,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Pro Monat *',
                    prefixIcon: const Icon(Icons.euro_rounded),
                    helperText: average != null && average > 0
                        ? 'Bisher im Schnitt ${money(average)} pro Monat'
                        : null,
                  ),
                  validator: (value) => (parseMoney(value) ?? 0) <= 0
                      ? 'Bitte einen positiven Betrag eingeben.'
                      : null,
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _carryOver,
                  onChanged: (value) => setState(() => _carryOver = value),
                  title: const Text('Rest übertragen'),
                  subtitle: const Text(
                    'Was in einem Monat übrig bleibt, kommt zum nächsten dazu.',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(onPressed: _save, child: const Text('Speichern')),
      ],
    );
  }
}
