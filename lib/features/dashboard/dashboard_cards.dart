part of 'dashboard_page.dart';

/// Shown once to users who kept the dark scheme from before the redesign.
class _LightDesignHint extends StatelessWidget {
  const _LightDesignHint({required this.onTry, required this.onDismiss});

  final VoidCallback onTry;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            IconTile(
              icon: Icons.light_mode_rounded,
              foreground: colors.income,
              background: colors.incomeSoft,
            ),
            Text(
              'Helle Ansicht ausprobieren?',
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            FilledButton(onPressed: onTry, child: const Text('Ausprobieren')),
            TextButton(onPressed: onDismiss, child: const Text('Nein, danke')),
          ],
        ),
      ),
    );
  }
}
