import 'package:flutter/material.dart';

/// The brightness setting: light, dark or following the system.
///
/// Stored in the `themeMode` preference as `system`, `light` or `dark`.
/// Values of the removed designs are read as dark (`bento`, `terminal`, both
/// were dark), anything else unknown as "system".
@immutable
class DesignChoice {
  const DesignChoice(this.mode);

  /// Reads a stored `themeMode` value.
  factory DesignChoice.parse(String? value) => switch (value) {
    'light' => const DesignChoice(ThemeMode.light),
    'dark' || 'bento' || 'terminal' => const DesignChoice(ThemeMode.dark),
    _ => const DesignChoice(ThemeMode.system),
  };

  final ThemeMode mode;

  /// The value written to the `themeMode` preference.
  String get storedValue => switch (mode) {
    ThemeMode.light => 'light',
    ThemeMode.dark => 'dark',
    ThemeMode.system => 'system',
  };

  /// All choices in menu order.
  static const all = [
    DesignChoice(ThemeMode.system),
    DesignChoice(ThemeMode.light),
    DesignChoice(ThemeMode.dark),
  ];

  /// Label for menus and the settings.
  String get label => switch (mode) {
    ThemeMode.light => 'Hell',
    ThemeMode.dark => 'Dunkel',
    ThemeMode.system => 'System',
  };

  @override
  bool operator ==(Object other) => other is DesignChoice && other.mode == mode;

  @override
  int get hashCode => mode.hashCode;
}

/// Shape and type decisions of the app design, beside the colors in
/// `WealthColors`.
@immutable
class DesignStyle extends ThemeExtension<DesignStyle> {
  const DesignStyle({
    required this.radiusCard,
    required this.radiusControl,
    required this.outlinedCards,
    required this.displayFont,
    required this.numberFont,
  });

  /// Corner radius of cards and tiles.
  final double radiusCard;

  /// Corner radius of buttons, fields and chips.
  final double radiusControl;

  /// Cards drawn as a thin line instead of a filled surface.
  final bool outlinedCards;

  /// Font family for headings.
  final String displayFont;

  /// Font family for large figures (amounts, percentages).
  final String numberFont;

  /// The one app design: tiles with a thin line, mid-size corners.
  static const standard = DesignStyle(
    radiusCard: 22,
    radiusControl: 14,
    outlinedCards: true,
    displayFont: 'PlusJakartaSans',
    numberFont: 'PlusJakartaSans',
  );

  static DesignStyle of(BuildContext context) =>
      Theme.of(context).extension<DesignStyle>() ?? standard;

  @override
  DesignStyle copyWith() => this;

  @override
  DesignStyle lerp(DesignStyle? other, double t) =>
      other == null || t < .5 ? this : other;
}
