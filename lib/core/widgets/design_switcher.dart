import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/design.dart';
import '../providers.dart';

/// Button that switches between light, dark and following the system.
///
/// With [expanded] it shows the three choices side by side (sidebar);
/// otherwise it is an icon button with a menu (phone headers).
class DesignSwitcher extends ConsumerWidget {
  const DesignSwitcher({super.key, this.expanded = false});

  final bool expanded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(designChoiceProvider);
    if (expanded) {
      // In the sidebar all three choices fit side by side: no menu needed.
      return SegmentedButton<DesignChoice>(
        showSelectedIcon: false,
        style: const ButtonStyle(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        segments: [
          for (final choice in DesignChoice.all)
            ButtonSegment(
              value: choice,
              tooltip: choice.label,
              icon: Icon(_icon(choice.mode), size: 18),
            ),
        ],
        selected: {current},
        onSelectionChanged: (value) => saveDesignChoice(ref, value.first),
      );
    }
    return PopupMenuButton<DesignChoice>(
      tooltip: 'Hell oder Dunkel',
      initialValue: current,
      onSelected: (choice) => saveDesignChoice(ref, choice),
      itemBuilder: (context) => [
        for (final choice in DesignChoice.all)
          CheckedPopupMenuItem<DesignChoice>(
            value: choice,
            checked: choice == current,
            child: Text(choice.label),
          ),
      ],
      child: SizedBox(
        width: 44,
        height: 44,
        child: Icon(_icon(current.mode), semanticLabel: 'Hell oder Dunkel'),
      ),
    );
  }

  static IconData _icon(ThemeMode mode) => switch (mode) {
    ThemeMode.system => Icons.brightness_auto_outlined,
    ThemeMode.light => Icons.light_mode_outlined,
    ThemeMode.dark => Icons.dark_mode_outlined,
  };
}
