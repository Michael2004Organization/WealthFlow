import 'package:flutter/material.dart';

import '../../app/app_theme.dart';
import '../../app/design.dart';

/// Building blocks for the tile ("Bento") pages: one petrol main tile with
/// the key figure, small tiles with one figure each, and the details below.

/// Background of a [StatTile]: plain, or softly tinted by meaning.
enum BentoTone { plain, mint, peach, sky }

/// The petrol main tile with the page's key figure.
class HeroTile extends StatelessWidget {
  const HeroTile({
    required this.label,
    required this.value,
    this.trailing,
    this.children = const [],
    super.key,
  });

  final String label;
  final String value;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    final style = DefaultTextStyle.of(context).style;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      decoration: BoxDecoration(
        color: colors.hero,
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
      ),
      child: DefaultTextStyle(
        style: style.copyWith(color: colors.onHero),
        child: IconTheme(
          data: IconThemeData(color: colors.onHero),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.onHero.withValues(alpha: .8),
                      ),
                    ),
                  ),
                  ?trailing,
                ],
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: TextStyle(
                    fontFamily: DesignStyle.of(context).numberFont,
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                    height: 1.1,
                    color: colors.onHero,
                    fontFeatures: AppTheme.tabular,
                  ),
                ),
              ),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// Muted line of text inside a [HeroTile].
class HeroNote extends StatelessWidget {
  const HeroNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13,
        color: WealthColors.of(context).onHero.withValues(alpha: .82),
      ),
    ),
  );
}

/// One figure in a small tile, optionally with a progress bar.
class StatTile extends StatelessWidget {
  const StatTile({
    required this.label,
    required this.value,
    this.sub,
    this.tone = BentoTone.plain,
    this.progress,
    this.leading,
    this.onTap,
    this.tooltip,
    super.key,
  });

  final String label;
  final String value;
  final String? sub;
  final BentoTone tone;

  /// 0 to 1; shows a bar under the value.
  final double? progress;
  final Widget? leading;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (background, accent) = switch (tone) {
      BentoTone.plain => (scheme.surface, scheme.primary),
      BentoTone.mint => (colors.incomeSoft, colors.income),
      BentoTone.peach => (
        dark ? const Color(0xff3a3220) : const Color(0xfffbf1de),
        colors.warning,
      ),
      BentoTone.sky => (
        dark ? const Color(0xff232b3d) : const Color(0xffe6ecf8),
        dark ? const Color(0xffa9bbec) : const Color(0xff3d5596),
      ),
    };
    Widget tile = Material(
      color: background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        side: tone == BentoTone.plain
            ? BorderSide(color: colors.border)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: colors.muted,
                      ),
                    ),
                  ),
                  if (onTap != null)
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: colors.muted,
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 10)],
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        value,
                        style: TextStyle(
                          fontFamily: DesignStyle.of(context).numberFont,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.4,
                          fontFeatures: AppTheme.tabular,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (progress != null) ...[
                const SizedBox(height: 10),
                ShareBar(share: progress!, color: accent, height: 6),
              ],
              if (sub != null) ...[
                const SizedBox(height: 4),
                Text(
                  sub!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: colors.muted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (tooltip != null) tile = Tooltip(message: tooltip!, child: tile);
    return tile;
  }
}

/// A thin rounded bar showing a share from 0 to 1.
class ShareBar extends StatelessWidget {
  const ShareBar({
    required this.share,
    this.color,
    this.height = 5,
    this.background,
    super.key,
  });

  final double share;
  final Color? color;
  final Color? background;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(height),
    child: LinearProgressIndicator(
      value: share.clamp(0, 1).toDouble(),
      minHeight: height,
      color: color ?? Theme.of(context).colorScheme.primary,
      backgroundColor:
          background ??
          Theme.of(context).colorScheme.onSurface.withValues(alpha: .08),
    ),
  );
}

/// Green or red pill with a gain, e.g. "+27,4 %".
class GainBadge extends StatelessWidget {
  const GainBadge({required this.text, required this.positive, super.key});

  final String text;
  final bool positive;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: positive ? colors.incomeSoft : colors.expenseSoft,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: positive ? colors.income : colors.expense,
          fontFeatures: AppTheme.tabular,
        ),
      ),
    );
  }
}

/// Small pill button "Label Wert ▾" that opens a menu of [options].
class FilterPill<T> extends StatelessWidget {
  const FilterPill({
    required this.label,
    required this.value,
    required this.options,
    required this.onSelected,
    this.icon,
    super.key,
  });

  final String label;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onSelected;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    return PopupMenuButton<T>(
      tooltip: label,
      initialValue: value,
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final MapEntry(:key, value: text) in options.entries)
          PopupMenuItem(value: key, child: Text(text)),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: colors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: colors.muted),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                options[value] ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: colors.muted),
              ),
            ),
            Icon(Icons.expand_more_rounded, size: 18, color: colors.muted),
          ],
        ),
      ),
    );
  }
}

/// A white tile with a title row and free content. [flush] lets list rows
/// run to the tile's edges while the title keeps its inset.
class BentoCard extends StatelessWidget {
  const BentoCard({
    required this.child,
    this.title,
    this.action,
    this.flush = false,
    super.key,
  });

  final String? title;
  final Widget? action;
  final Widget child;
  final bool flush;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    return Material(
      color: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.fromLTRB(flush ? 0 : 18, 16, flush ? 0 : 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title != null || action != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  flush ? 18 : 0,
                  0,
                  flush ? 10 : 0,
                  10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title ?? '',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    ?action,
                  ],
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

/// Lays tiles out in rows of [columns]; each entry spans its flex count.
/// Tiles in one row share the row's height.
class BentoGrid extends StatelessWidget {
  const BentoGrid({
    required this.columns,
    required this.children,
    this.gap = 14,
    super.key,
  });

  final int columns;
  final List<(int span, Widget child)> children;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final rows = <List<(int, Widget)>>[];
    var used = columns;
    for (final (span, child) in children) {
      final width = span.clamp(1, columns);
      if (used + width > columns) {
        rows.add([]);
        used = 0;
      }
      rows.last.add((width, child));
      used += width;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, row) in rows.indexed) ...[
          if (index > 0) SizedBox(height: gap),
          if (row.length == 1 && row.single.$1 == columns)
            row.single.$2
          else
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, (span, child)) in row.indexed) ...[
                    if (i > 0) SizedBox(width: gap),
                    Expanded(flex: span, child: child),
                  ],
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

/// Main tile on the left, four small tiles in a 2×2 block on the right;
/// on phones the main tile on top and the small tiles two by two.
class HeroWithStats extends StatelessWidget {
  const HeroWithStats({required this.hero, required this.stats, super.key});

  final Widget hero;
  final List<Widget> stats;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final pairs = [
        for (var i = 0; i < stats.length; i += 2)
          BentoGrid(
            columns: 2,
            gap: 12,
            children: [
              (1, stats[i]),
              if (i + 1 < stats.length) (1, stats[i + 1]),
            ],
          ),
      ];
      final statColumn = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, pair) in pairs.indexed) ...[
            if (i > 0) const SizedBox(height: 12),
            pair,
          ],
        ],
      );
      if (constraints.maxWidth < 900) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [hero, const SizedBox(height: 12), statColumn],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 2, child: hero),
            const SizedBox(width: 14),
            Expanded(flex: 2, child: statColumn),
          ],
        ),
      );
    },
  );
}
