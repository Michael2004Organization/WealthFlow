import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/amount_input.dart';
import 'package:wealthflow_core/finance/savings_goal_progress.dart';

import '../../app/app_theme.dart';
import '../../core/providers.dart';
import '../../core/widgets/common_widgets.dart';
import '../../core/widgets/save_feedback.dart';
import 'cashflow_page.dart' show householdBalancesProvider;

/// Sparziele: target, date and the monthly rate it takes.
class SavingsGoalsPage extends ConsumerWidget {
  const SavingsGoalsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(savingsGoalsProvider);
    final accounts = ref.watch(householdBalancesProvider);
    final orders =
        ref.watch(standingOrdersProvider).valueOrNull ??
        const <StandingOrder>[];
    final now = DateTime.now();
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Sparziele',
                action: FilledButton.icon(
                  onPressed: () => showSavingsGoalEditor(context, ref),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Sparziel'),
                ),
              ),
              Expanded(
                child: goals.when(
                  loading: () => const LoadingPlaceholder(),
                  error: (error, _) => LoadErrorMessage(
                    'Sparziele konnten nicht geladen werden',
                    error: error,
                  ),
                  data: (items) => items.isEmpty
                      ? EmptyState(
                          icon: Icons.flag_rounded,
                          title: 'Noch kein Sparziel',
                          message:
                              'Lege fest, worauf du sparst und bis wann. Du '
                              'siehst dann, wie viel du im Monat zurücklegen '
                              'musst.',
                          action: FilledButton.icon(
                            onPressed: () =>
                                showSavingsGoalEditor(context, ref),
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('Sparziel anlegen'),
                          ),
                        )
                      : ListView.separated(
                          itemCount: items.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 12),
                          itemBuilder: (context, index) => _GoalCard(
                            progress: savingsGoalProgress(
                              items[index],
                              accountBalances: {
                                for (final item in accounts)
                                  item.account.id: item.balance,
                              },
                              orders: orders,
                              today: now,
                            ),
                            account: accounts
                                .where(
                                  (item) =>
                                      item.account.id == items[index].accountId,
                                )
                                .firstOrNull
                                ?.account,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GoalCard extends ConsumerWidget {
  const _GoalCard({required this.progress, required this.account});

  final SavingsGoalProgress progress;
  final Account? account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = WealthColors.of(context);
    final goal = progress.goal;
    final (hint, tone) = _hint(colors);
    if (progress.reached) {
      // Once per goal: a little celebration when it is first seen reached.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          celebrateOnce(
            context,
            key: 'savingsGoal.${goal.id}',
            message: 'Sparziel „${goal.name}“ erreicht!',
          );
        }
      });
    }
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        onTap: () => showSavingsGoalEditor(context, ref, goal: goal),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      goal.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (value) => value == 'edit'
                        ? showSavingsGoalEditor(context, ref, goal: goal)
                        : _delete(context, ref),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Bearbeiten')),
                      PopupMenuItem(value: 'delete', child: Text('Löschen')),
                    ],
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${money(progress.saved)} von ${money(goal.targetAmount)}'
                      '${goal.targetDate == null ? '' : ' bis ${DateFormat('dd.MM.yyyy').format(goal.targetDate!)}'}',
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: progress.ratio,
                        minHeight: 10,
                        semanticsLabel: goal.name,
                        semanticsValue: '${(progress.ratio * 100).floor()} %',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      hint,
                      style: TextStyle(
                        color: tone,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (goal.accountId.isNotEmpty)
                      Text(
                        account == null
                            ? 'Das verknüpfte Konto gibt es nicht mehr. '
                                  'Wähle ein anderes.'
                            : 'Konto ${account!.label}',
                        style: TextStyle(fontSize: 12, color: colors.muted),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  (String, Color?) _hint(WealthColors colors) {
    if (progress.reached) return ('Ziel erreicht', colors.income);
    final remaining = 'Es fehlen noch ${money(progress.remaining)}';
    if (progress.isOverdue(DateTime.now())) {
      return ('$remaining, das Datum ist vorbei.', colors.expense);
    }
    final needed = progress.neededPerMonth;
    final planned = progress.plannedPerMonth;
    if (needed == null) {
      final reached = progress.reachedOn;
      return (
        reached == null
            ? '$remaining.'
            : '$remaining. Mit deinen Daueraufträgen (${money(planned)} im '
                  'Monat) etwa im ${monthLabel(reached)} erreicht.',
        null,
      );
    }
    if (planned <= 0) {
      return ('$remaining, das sind ${money(needed)} im Monat.', null);
    }
    return progress.missingPerMonth <= .005
        ? (
            'Auf Kurs: ${money(planned)} im Monat per Dauerauftrag, nötig '
                'sind ${money(needed)}.',
            colors.income,
          )
        : (
            'Nötig sind ${money(needed)} im Monat, per Dauerauftrag kommen '
                '${money(planned)}. Es fehlen '
                '${money(progress.missingPerMonth)} im Monat.',
            colors.expense,
          );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final goal = progress.goal;
    if (!await confirmDelete(
      context,
      title: 'Sparziel löschen?',
      message: '„${goal.name}“ wird entfernt. Dein Geld bleibt, wo es ist.',
    )) {
      return;
    }
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final database = ref.read(databaseProvider);
    final deleted = await saveWithFeedback(
      context,
      () => database.deleteSavingsGoal(goal.id, goal.userId),
      failure: 'Löschen fehlgeschlagen',
      source: 'Sparziel löschen',
    );
    if (deleted) {
      showDeletedWithUndo(
        messenger,
        'Sparziel gelöscht',
        () => database.restoreSavingsGoal(goal.id, goal.userId),
      );
    }
  }
}

Future<void> showSavingsGoalEditor(
  BuildContext context,
  WidgetRef ref, {
  SavingsGoal? goal,
}) async {
  final userId = ref.read(currentUserIdProvider);
  if (userId == null) return;
  // One account can only stand for one goal, or its money counts twice.
  final taken = {
    for (final other
        in ref.read(savingsGoalsProvider).valueOrNull ?? const <SavingsGoal>[])
      if (other.id != goal?.id) other.accountId,
  };
  final value = await showDialog<SavingsGoalsCompanion>(
    context: context,
    builder: (_) => _GoalEditor(
      userId: userId,
      goal: goal,
      accounts: [
        for (final item in ref.read(householdBalancesProvider))
          if (!taken.contains(item.account.id)) item.account,
      ],
    ),
  );
  if (value == null || !context.mounted) return;
  await saveWithFeedback(
    context,
    () => ref.read(databaseProvider).saveSavingsGoal(value),
    source: 'Sparziel speichern',
  );
}

class _GoalEditor extends StatefulWidget {
  const _GoalEditor({
    required this.userId,
    required this.goal,
    required this.accounts,
  });

  final String userId;
  final SavingsGoal? goal;
  final List<Account> accounts;

  @override
  State<_GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends State<_GoalEditor> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.goal?.name ?? '');
  late final _target = TextEditingController(
    text: widget.goal == null
        ? ''
        : formatAmountInput(widget.goal!.targetAmount),
  );
  late final _saved = TextEditingController(
    text: widget.goal == null || widget.goal!.savedAmount == 0
        ? ''
        : formatAmountInput(widget.goal!.savedAmount),
  );
  late DateTime? _date = widget.goal?.targetDate;
  late String _accountId =
      widget.accounts.any((item) => item.id == widget.goal?.accountId)
      ? widget.goal!.accountId
      : '';

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    _saved.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = _date ?? DateTime(now.year + 1, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: current.isBefore(today) ? current : today,
      lastDate: DateTime(now.year + 60),
    );
    if (picked != null) setState(() => _date = picked);
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final now = DateTime.now().toUtc();
    Navigator.pop(
      context,
      SavingsGoalsCompanion.insert(
        id: widget.goal?.id ?? const Uuid().v4(),
        userId: widget.userId,
        name: _name.text.trim(),
        targetAmount: parseMoney(_target.text)!,
        targetDate: Value(_date),
        accountId: Value(_accountId),
        savedAmount: Value(
          _accountId.isEmpty ? parseMoney(_saved.text) ?? 0 : 0,
        ),
        createdAt: widget.goal?.createdAt ?? now,
        updatedAt: now,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.goal == null ? 'Sparziel anlegen' : 'Sparziel ändern'),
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
                controller: _name,
                autofocus: widget.goal == null,
                decoration: const InputDecoration(
                  labelText: 'Wofür? *',
                  prefixIcon: Icon(Icons.flag_outlined),
                ),
                validator: (value) => (value?.trim().isEmpty ?? true)
                    ? 'Bitte einen Namen eingeben.'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _target,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Zielbetrag *',
                  prefixIcon: Icon(Icons.savings_outlined),
                ),
                validator: (value) => (parseMoney(value) ?? 0) <= 0
                    ? 'Bitte einen positiven Betrag eingeben.'
                    : null,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.event_rounded),
                label: Text(
                  _date == null
                      ? 'Zieldatum wählen (optional)'
                      : 'Bis ${DateFormat('dd.MM.yyyy').format(_date!)}',
                ),
              ),
              if (_date != null)
                TextButton(
                  onPressed: () => setState(() => _date = null),
                  child: const Text('Ohne Datum sparen'),
                ),
              const SizedBox(height: 12),
              if (widget.accounts.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  initialValue: _accountId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Gespart wird auf',
                    helperText: _accountId.isEmpty
                        ? null
                        : 'Der ganze Kontostand zählt als gespart.',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Kein Konto'),
                    ),
                    for (final account in widget.accounts)
                      DropdownMenuItem(
                        value: account.id,
                        child: Text(
                          account.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _accountId = value ?? ''),
                ),
                const SizedBox(height: 12),
              ],
              if (_accountId.isEmpty)
                TextFormField(
                  controller: _saved,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Schon gespart',
                    prefixIcon: Icon(Icons.euro_rounded),
                  ),
                  validator: (value) =>
                      (value?.trim().isEmpty ?? true) ||
                          (parseMoney(value) ?? -1) >= 0
                      ? null
                      : 'Bitte einen gültigen Betrag eingeben.',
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
