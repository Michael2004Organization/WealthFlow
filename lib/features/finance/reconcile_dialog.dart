import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/amount_input.dart';

import '../../app/app_theme.dart';
import '../../core/providers.dart';
import '../../core/widgets/common_widgets.dart';
import '../../core/widgets/save_feedback.dart';

/// Compares the balance in the app ([current]) with the one the bank shows
/// and corrects the difference.
Future<void> showReconcileDialog(
  BuildContext context,
  WidgetRef ref, {
  required Account account,
  required double current,
}) async {
  final result = await showDialog<({double actual, bool asBooking})>(
    context: context,
    builder: (_) => _ReconcileDialog(account: account, current: current),
  );
  if (result == null || !context.mounted) return;
  await saveWithFeedback(
    context,
    () => ref
        .read(databaseProvider)
        .reconcileAccount(
          userId: account.userId,
          accountId: account.id,
          actual: result.actual,
          asBooking: result.asBooking,
        ),
    source: 'Kontoabgleich',
  );
}

class _ReconcileDialog extends StatefulWidget {
  const _ReconcileDialog({required this.account, required this.current});

  final Account account;
  final double current;

  @override
  State<_ReconcileDialog> createState() => _ReconcileDialogState();
}

class _ReconcileDialogState extends State<_ReconcileDialog> {
  final _actual = TextEditingController();
  var _asBooking = false;

  @override
  void dispose() {
    _actual.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    String amount(double value) =>
        money(value, currency: widget.account.currency);
    final actual = parseMoney(_actual.text);
    final difference = actual == null ? null : actual - widget.current;
    final matches = difference != null && difference.abs() < .005;
    return AlertDialog(
      title: const Text('Mit der Bank abgleichen'),
      content: SizedBox(
        width: (MediaQuery.sizeOf(context).width - 64).clamp(280, 440),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${widget.account.label} steht in der App bei '
                '${amount(widget.current)}.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _actual,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Kontostand laut Bank',
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (difference != null) ...[
                const SizedBox(height: 12),
                Text(
                  matches
                      ? 'Beide Stände stimmen überein.'
                      : 'Differenz: ${difference > 0 ? '+' : ''}'
                            '${amount(difference)}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: matches
                        ? colors.income
                        : difference > 0
                        ? null
                        : colors.expense,
                  ),
                ),
              ],
              if (difference != null &&
                  !matches &&
                  widget.account.usageType != 'portfolio')
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _asBooking,
                  onChanged: (value) => setState(() => _asBooking = value),
                  title: const Text('Differenz als Buchung erfassen'),
                  subtitle: const Text(
                    'Sie zählt dann in Budget und Auswertung. Sonst wird nur '
                    'der Kontostand angepasst.',
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(matches ? 'Fertig' : 'Abbrechen'),
        ),
        if (!matches)
          FilledButton(
            onPressed: actual == null
                ? null
                : () => Navigator.pop(context, (
                    actual: actual,
                    asBooking: _asBooking,
                  )),
            child: const Text('Übernehmen'),
          ),
      ],
    );
  }
}
