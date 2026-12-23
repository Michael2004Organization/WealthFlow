import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/app_theme.dart';
import 'privacy_button.dart';

/// Disposes a controller of a dialog or sheet once its closing animation is
/// over.
///
/// `await showDialog(...)` returns as soon as the dialog is popped, but the
/// dialog is still built for a few frames while it fades out. Disposing its
/// text controllers right away makes those frames fail with "A
/// TextEditingController was used after being disposed". Waiting 400 ms of
/// frames covers every route transition in the app.
void disposeAfterClose(ChangeNotifier notifier) {
  const delay = Duration(milliseconds: 400);
  Duration? start;
  void check(Duration stamp) {
    start ??= stamp;
    if (stamp - start! >= delay) {
      notifier.dispose();
    } else {
      SchedulerBinding.instance.scheduleFrameCallback(check);
    }
  }

  SchedulerBinding.instance.scheduleFrameCallback(check);
}

/// Standard currency of the signed-in user, used when [money] gets none.
String moneyCurrency = 'EUR';

/// Privat-Modus: every amount formatted by [money] shows as "•••• €".
/// Set from `privacyModeProvider` by the app root, which rebuilds the tree.
bool hideAmounts = false;

/// One formatter per currency; building one parses locale data, and lists
/// format thousands of amounts per frame.
final _moneyFormats = <String, NumberFormat>{};

String money(num value, {String? currency}) {
  final name = currency ?? moneyCurrency;
  final format = _moneyFormats.putIfAbsent(
    name,
    () => NumberFormat.simpleCurrency(locale: 'de_DE', name: name),
  );
  return hideAmounts ? '•••• ${format.currencySymbol}' : format.format(value);
}

/// A quantity with every decimal that matters (fractions of savings-plan
/// shares included), without trailing zeros: 0,1234 · 12 · 1.000,5.
String quantityText(num value) =>
    NumberFormat('#,##0.########', 'de_DE').format(value);

const _weekdays = [
  'Montag',
  'Dienstag',
  'Mittwoch',
  'Donnerstag',
  'Freitag',
  'Samstag',
  'Sonntag',
];

/// The WealthFlow mark: a rising line on a petrol tile. The app icons in
/// android/, web/ and windows/ are drawn from the same points
/// (tool/generate_icons.py).
class AppLogo extends StatelessWidget {
  const AppLogo({this.size = 36, super.key});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'WealthFlow',
      child: CustomPaint(
        size: Size.square(size),
        painter: _LogoPainter(tile: scheme.primary, line: scheme.onPrimary),
      ),
    );
  }
}

/// Shared with tool/generate_icons.py; change both together.
const logoLinePoints = [
  Offset(.22, .66),
  Offset(.40, .46),
  Offset(.54, .58),
  Offset(.78, .32),
];

class _LogoPainter extends CustomPainter {
  const _LogoPainter({required this.tile, required this.line});

  final Color tile;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(side * .28)),
      Paint()..color = tile,
    );
    final path = Path()
      ..moveTo(logoLinePoints.first.dx * side, logoLinePoints.first.dy * side);
    for (final point in logoLinePoints.skip(1)) {
      path.lineTo(point.dx * side, point.dy * side);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = side * .085
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.tile != tile || old.line != line;
}

/// German month names, independent of loaded locale data.
const monthNames = [
  'Januar',
  'Februar',
  'März',
  'April',
  'Mai',
  'Juni',
  'Juli',
  'August',
  'September',
  'Oktober',
  'November',
  'Dezember',
];
const shortMonthNames = [
  'Jan',
  'Feb',
  'Mär',
  'Apr',
  'Mai',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Okt',
  'Nov',
  'Dez',
];

/// "November 2026".
String monthLabel(DateTime date) =>
    '${monthNames[date.month - 1]} ${date.year}';

/// German day names without depending on loaded locale data.
String weekdayName(DateTime date) => _weekdays[date.weekday - 1];
String shortMonthName(DateTime date) => shortMonthNames[date.month - 1];

/// "5. Nov."; May has no abbreviation dot.
String shortDate(DateTime date) =>
    '${date.day}. ${shortMonthName(date)}${date.month == 5 ? '' : '.'}';

/// A form-compatible dropdown whose options are filtered while the user types.
///
/// This deliberately mirrors the small subset of [DropdownButtonFormField]
/// used throughout WealthFlow, so every selector behaves consistently with a
/// keyboard, mouse, or software keyboard.
class SearchableDropdownButtonFormField<T> extends StatelessWidget {
  const SearchableDropdownButtonFormField({
    required this.items,
    this.initialValue,
    this.onChanged,
    this.onSaved,
    this.validator,
    this.decoration = const InputDecoration(),
    this.isExpanded = false,
    this.isDense = true,
    this.menuMaxHeight,
    this.autovalidateMode,
    this.focusNode,
    this.autofocus = false,
    super.key,
  });

  final List<DropdownMenuItem<T>>? items;
  final T? initialValue;
  final ValueChanged<T?>? onChanged;
  final FormFieldSetter<T>? onSaved;
  final FormFieldValidator<T>? validator;
  final InputDecoration decoration;
  final bool isExpanded;
  final bool isDense;
  final double? menuMaxHeight;
  final AutovalidateMode? autovalidateMode;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final options = items ?? <DropdownMenuItem<T>>[];
    final enabled = onChanged != null && options.isNotEmpty;
    return FormField<T>(
      initialValue: initialValue,
      onSaved: onSaved,
      validator: validator,
      autovalidateMode: autovalidateMode,
      enabled: enabled,
      // AlertDialog measures intrinsic widths before laying out its content.
      // Let DropdownMenu handle expansion itself: a LayoutBuilder here breaks
      // that measurement and leaves the dialog without a hit-testable size.
      builder: (state) => DropdownMenu<T>(
        enabled: enabled,
        menuHeight: menuMaxHeight,
        initialSelection: state.value,
        focusNode: focusNode,
        requestFocusOnTap: true,
        enableFilter: true,
        enableSearch: true,
        expandedInsets: isExpanded ? EdgeInsets.zero : null,
        dropdownMenuEntries: [
          for (final item in options)
            DropdownMenuEntry<T>(
              value: item.value as T,
              label: _dropdownSearchLabel(item),
              labelWidget: item.child,
              enabled: item.enabled,
            ),
        ],
        filterCallback: (entries, query) {
          final normalized = query.trim().toLowerCase();
          if (normalized.isEmpty) return entries;
          final startsWith = <DropdownMenuEntry<T>>[];
          final contains = <DropdownMenuEntry<T>>[];
          for (final entry in entries) {
            final label = entry.label.toLowerCase();
            if (label.startsWith(normalized)) {
              startsWith.add(entry);
            } else if (label.contains(normalized)) {
              contains.add(entry);
            }
          }
          return [...startsWith, ...contains];
        },
        decorationBuilder: (context, menuController) => decoration.copyWith(
          isDense: isDense,
          errorText: state.errorText,
          suffixIcon: IconButton(
            tooltip: menuController.isOpen
                ? 'Auswahl schließen'
                : 'Auswahl öffnen oder Suchtext eingeben',
            onPressed: enabled
                ? () {
                    if (menuController.isOpen) {
                      menuController.close();
                    } else {
                      menuController.open();
                    }
                  }
                : null,
            icon: Icon(
              menuController.isOpen
                  ? Icons.arrow_drop_up_rounded
                  : Icons.arrow_drop_down_rounded,
            ),
          ),
        ),
        onSelected: enabled
            ? (value) {
                if (value == null) return;
                state.didChange(value);
                onChanged?.call(value);
              }
            : null,
      ),
    );
  }
}

String _dropdownSearchLabel<T>(DropdownMenuItem<T> item) {
  final child = item.child;
  if (child is Text && child.data?.trim().isNotEmpty == true) {
    return child.data!.trim();
  }
  return item.value?.toString() ?? '';
}

/// User-facing message for data that failed to load. The technical [error]
/// only goes to the debug log.
class LoadErrorMessage extends StatelessWidget {
  LoadErrorMessage(this.message, {required Object error, super.key}) {
    debugPrint('$message: $error');
  }

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        '$message. Bitte die App neu starten.',
        textAlign: TextAlign.center,
      ),
    ),
  );
}

/// Page title with an optional action on the right (or below on phones).
class PageHeader extends StatelessWidget {
  const PageHeader({
    required this.title,
    this.action,
    this.actionBelow = false,
    this.actionInline = false,
    this.titleSingleLine = false,
    super.key,
  });

  final String title;
  final Widget? action;
  final bool actionBelow;

  /// Keeps [action] beside the title on phones, e.g. a row of icon buttons.
  final bool actionInline;
  final bool titleSingleLine;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 520;
    final style = Theme.of(context).textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.w800,
      fontSize: compact ? 24 : 28,
    );
    // Phones have no sidebar with the eye: every page offers it here.
    final showPrivacy = MediaQuery.sizeOf(context).width < 900;
    final titleText = titleSingleLine
        ? FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(title, maxLines: 1, softWrap: false, style: style),
          )
        : Text(title, style: style);
    final text = showPrivacy
        ? Row(
            children: [
              Expanded(child: titleText),
              const PrivacyButton(),
            ],
          )
        : titleText;
    return Padding(
      padding: EdgeInsets.fromLTRB(4, compact ? 4 : 8, 4, compact ? 16 : 20),
      // Icon actions stay beside the title, wider ones move below on phones.
      child:
          (compact &&
                  !actionInline &&
                  action is! PopupMenuButton &&
                  action is! IconButton) ||
              actionBelow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                text,
                if (action != null) ...[const SizedBox(height: 12), action!],
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: text),
                if (action != null) ...[const SizedBox(width: 12), action!],
              ],
            ),
    );
  }
}

/// Section heading inside a page, with an optional link-style action.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {this.action, super.key});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        ?action,
      ],
    ),
  );
}

/// Small uppercase label above a key figure.
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {this.color, super.key});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      letterSpacing: .6,
      color: color ?? WealthColors.of(context).muted,
    ),
  );
}

/// Rounded square with an icon or a short text, used to mark list rows.
class IconTile extends StatelessWidget {
  const IconTile({
    this.icon,
    this.label,
    this.background,
    this.foreground,
    this.size = 40,
    super.key,
  });

  final IconData? icon;
  final String? label;
  final Color? background;
  final Color? foreground;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    final fg = foreground ?? colors.income;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background ?? colors.incomeSoft,
        borderRadius: BorderRadius.circular(size * .3),
      ),
      child: label != null
          ? Text(
              label!,
              maxLines: 1,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: fg,
              ),
            )
          : Icon(icon, size: size * .5, color: fg),
    );
  }
}

/// Signed money text: income with "+", expenses with "−", transfers without a
/// sign. The sign carries the meaning, the color only supports it.
String signedMoney(
  num value, {
  required bool income,
  bool neutral = false,
  String? currency,
}) {
  final text = money(value.abs(), currency: currency);
  if (neutral) return text;
  return '${income ? '+' : '−'} $text';
}

class AmountText extends StatelessWidget {
  const AmountText(
    this.value, {
    required this.income,
    this.neutral = false,
    this.currency,
    this.style,
    super.key,
  });

  /// Expenses and gains or losses whose sign is the value's own sign.
  AmountText.change(num value, {String? currency, TextStyle? style, Key? key})
    : this(
        value.abs(),
        income: value >= 0,
        currency: currency,
        style: style,
        key: key,
      );

  final num value;
  final bool income;
  final bool neutral;
  final String? currency;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final colors = WealthColors.of(context);
    return Text(
      signedMoney(value, income: income, neutral: neutral, currency: currency),
      maxLines: 1,
      style: (style ?? const TextStyle(fontWeight: FontWeight.w700)).copyWith(
        color: neutral
            ? Theme.of(context).colorScheme.onSurface
            : colors.amount(income: income),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    super.key,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final content = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: WealthColors.of(context).incomeSoft,
                borderRadius: BorderRadius.circular(AppTheme.radiusCard),
              ),
              child: Icon(
                icon,
                size: 34,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Text(message, textAlign: TextAlign.center),
            ),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        );
        if (!constraints.hasBoundedHeight) {
          return Center(
            child: Padding(padding: const EdgeInsets.all(36), child: content),
          );
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 48).clamp(0, double.infinity),
            ),
            child: Center(child: content),
          ),
        );
      },
    );
  }
}

class MetricCard extends StatelessWidget {
  const MetricCard({
    required this.title,
    required this.value,
    required this.icon,
    this.color,
    this.caption,
    this.captionColor,
    this.onTap,
    super.key,
  });

  final String title;
  final String value;
  final IconData icon;

  /// Accent of the icon; defaults to the theme's primary color.
  final Color? color;
  final String? caption;
  final Color? captionColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? Theme.of(context).colorScheme.primary;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Eyebrow(title)),
                  IconTile(
                    icon: icon,
                    size: 32,
                    foreground: accent,
                    background: accent.withValues(alpha: .12),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (caption != null) ...[
                const SizedBox(height: 4),
                Text(
                  caption!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: captionColor,
                    fontWeight: captionColor == null ? null : FontWeight.w600,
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

Future<bool> confirmDelete(
  BuildContext context, {
  required String title,
  required String message,
}) async {
  return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Abbrechen'),
            ),
            FilledButton.tonal(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Löschen'),
            ),
          ],
        ),
      ) ??
      false;
}

/// An exchange rate for an input field: up to 6 decimals, no trailing zeros.
String rateText(double rate) => rate
    .toStringAsFixed(6)
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '');

/// An amount per share with every decimal that matters (at least 2, up to
/// 6): 0,2715 $ · 1,50 €. Respects the Privat-Modus.
String perShareMoney(num value, {String? currency}) {
  final name = currency ?? moneyCurrency;
  final symbol = NumberFormat.simpleCurrency(
    locale: 'de_DE',
    name: name,
  ).currencySymbol;
  if (hideAmounts) return '•••• $symbol';
  return '${NumberFormat('#,##0.00####', 'de_DE').format(value)} $symbol';
}

/// A number for display with German separators: 4,5 · 15,00 · 1.234,5.
String germanNumber(num value, [int decimals = 2]) => NumberFormat(
  decimals == 0 ? '#,##0' : '#,##0.${'0' * decimals}',
  'de_DE',
).format(value);

/// Grey blocks in the shape of the page's cards, shown while data loads.
///
/// Calmer than a spinner, and the page does not jump once the data is there.
class LoadingPlaceholder extends StatefulWidget {
  const LoadingPlaceholder({this.blocks = 4, super.key});

  final int blocks;

  @override
  State<LoadingPlaceholder> createState() => _LoadingPlaceholderState();
}

class _LoadingPlaceholderState extends State<LoadingPlaceholder>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    lowerBound: .45,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = WealthColors.of(context).neutralSoft;
    Widget block(double height) => Container(
      height: height,
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
      ),
    );
    return Semantics(
      label: 'Wird geladen',
      child: FadeTransition(
        opacity: _pulse,
        child: ListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            block(96),
            for (var i = 1; i < widget.blocks; i++) block(64),
          ],
        ),
      ),
    );
  }
}

/// A small "nothing here yet" note inside a card or chart.
/// Swiping sideways over [child] moves one month back or forward, like the
/// arrow buttons next to the month name. [onNext] null means no later month.
class MonthSwipe extends StatelessWidget {
  const MonthSwipe({
    required this.onPrevious,
    required this.onNext,
    required this.child,
    super.key,
  });

  final VoidCallback onPrevious;
  final VoidCallback? onNext;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onHorizontalDragEnd: (details) {
      final velocity = details.primaryVelocity ?? 0;
      if (velocity > 300) onPrevious();
      if (velocity < -300) onNext?.call();
    },
    child: child,
  );
}

class InlineEmpty extends StatelessWidget {
  const InlineEmpty({required this.text, this.icon, super.key});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final muted = WealthColors.of(context).muted;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon ?? Icons.inbox_outlined, color: muted, size: 28),
            const SizedBox(height: 8),
            Text(
              text,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Reveals a chart from left to right the first time it is shown.
///
/// Only paints less while it runs; the layout keeps the chart's full size,
/// so nothing around it moves.
class ChartReveal extends StatelessWidget {
  const ChartReveal({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 700),
    curve: Curves.easeOutCubic,
    child: child,
    // Once revealed the chart is no longer clipped, so tooltips may reach
    // past its edges.
    builder: (context, value, child) => value >= 1
        ? child!
        : ClipRect(clipper: _RevealClipper(value), child: child),
  );
}

class _RevealClipper extends CustomClipper<Rect> {
  _RevealClipper(this.share);

  final double share;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, -8, size.width * share, size.height + 16);

  @override
  bool shouldReclip(_RevealClipper old) => old.share != share;
}

/// A soft fade from [color] to transparent for the area under a line.
LinearGradient chartAreaGradient(Color color) => LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [color.withValues(alpha: .28), color.withValues(alpha: 0)],
);

/// Up to two initials of a merchant, e.g. "RE" for Rewe, "DB" for
/// Deutsche Bahn.
String merchantInitials(String name) {
  final words = name
      .trim()
      .split(RegExp(r'[\s\-_.&]+'))
      .where((word) => word.isNotEmpty)
      .toList();
  if (words.isEmpty) return '';
  if (words.length == 1) {
    final word = words.single;
    return word.substring(0, word.length < 2 ? word.length : 2).toUpperCase();
  }
  return (words[0][0] + words[1][0]).toUpperCase();
}

/// Shows a short confetti burst and [message], once per [key] and user.
Future<void> celebrateOnce(
  BuildContext context, {
  required String key,
  required String message,
}) async {
  final preferences = await SharedPreferences.getInstance();
  final flag = 'celebrated.$key';
  if (preferences.getBool(flag) ?? false) return;
  await preferences.setBool(flag, true);
  if (!context.mounted) return;
  final overlay = Overlay.maybeOf(context);
  if (overlay == null) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) =>
        IgnorePointer(child: _Confetti(onDone: () => entry.remove())),
  );
  overlay.insert(entry);
  ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text('🎉 $message')));
}

class _Confetti extends StatefulWidget {
  const _Confetti({required this.onDone});

  final VoidCallback onDone;

  @override
  State<_Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<_Confetti>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..forward().whenComplete(widget.onDone);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) => CustomPaint(
      size: Size.infinite,
      painter: _ConfettiPainter(
        _controller.value,
        WealthColors.of(context).chart,
      ),
    ),
  );
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.progress, this.colors);

  final double progress;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    const pieces = 60;
    for (var i = 0; i < pieces; i++) {
      // Fixed pseudo-random spread per piece, so frames stay consistent.
      final seed = (i * 7919) % 1000 / 1000;
      final drift = ((i * 104729) % 1000 / 1000 - .5) * .5;
      final x = size.width * (seed + drift * progress);
      final y = -20 + (size.height + 40) * progress * (.6 + (i % 5) * .1);
      paint.color = colors[i % colors.length].withValues(
        alpha: (1 - progress).clamp(0, 1),
      );
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(progress * 6 * (i.isEven ? 1 : -1));
      canvas.drawRect(const Rect.fromLTWH(-4, -2, 8, 4), paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.progress != progress;
}
