import 'package:flutter/material.dart';

import '../app/app_theme.dart';

/// Icon and colour for a booking category, so a booking is recognised at a
/// glance in lists and charts. Categories are free text, so the icon comes
/// from keywords in the name and the colour from a stable hash of it: the
/// same category always gets the same colour.
abstract final class CategoryStyle {
  static const _icons = <(List<String>, IconData)>[
    (
      ['lebensmittel', 'supermarkt', 'einkauf', 'bäcker', 'essen'],
      Icons.shopping_basket_outlined,
    ),
    (
      ['restaurant', 'café', 'cafe', 'imbiss', 'lieferdienst'],
      Icons.restaurant_outlined,
    ),
    (['miete', 'wohnen', 'nebenkosten', 'haus'], Icons.home_outlined),
    (['strom', 'gas', 'energie', 'heizung', 'wasser'], Icons.bolt_outlined),
    (
      ['tank', 'auto', 'kfz', 'fahrzeug', 'werkstatt', 'parken'],
      Icons.directions_car_outlined,
    ),
    (
      ['bahn', 'bus', 'öpnv', 'ticket', 'fahrt', 'mobilität'],
      Icons.train_outlined,
    ),
    (['versicherung'], Icons.shield_outlined),
    (
      ['gesundheit', 'apotheke', 'arzt', 'medizin'],
      Icons.local_hospital_outlined,
    ),
    (['sport', 'fitness', 'verein'], Icons.fitness_center_outlined),
    (['urlaub', 'reise', 'hotel', 'flug'], Icons.flight_outlined),
    (['kleidung', 'mode', 'schuhe'], Icons.checkroom_outlined),
    (['handy', 'internet', 'telefon', 'mobilfunk'], Icons.wifi_outlined),
    (['abo', 'streaming', 'vertrag', 'mitglied'], Icons.subscriptions_outlined),
    (
      ['freizeit', 'hobby', 'kino', 'unterhaltung'],
      Icons.local_activity_outlined,
    ),
    (['geschenk', 'spende'], Icons.card_giftcard_outlined),
    (['bildung', 'kurs', 'buch', 'schule', 'studium'], Icons.school_outlined),
    (['kind', 'familie'], Icons.family_restroom_outlined),
    (['haustier', 'tier'], Icons.pets_outlined),
    (['gehalt', 'lohn', 'einkommen', 'bonus'], Icons.payments_outlined),
    (['spar', 'anlage', 'depot', 'invest'], Icons.savings_outlined),
    (['dividende', 'zins'], Icons.trending_up_rounded),
    (['steuer', 'gebühr', 'bank'], Icons.account_balance_outlined),
    (['bargeld', 'abhebung'], Icons.local_atm_outlined),
    (['elektronik', 'technik', 'computer'], Icons.devices_outlined),
    (['haushalt', 'drogerie', 'möbel'], Icons.chair_outlined),
  ];

  /// The icon for [category], or null when no keyword matches.
  static IconData? icon(String category) {
    final name = category.toLowerCase();
    if (name.isEmpty) return null;
    for (final (keywords, icon) in _icons) {
      if (keywords.any(name.contains)) return icon;
    }
    return null;
  }

  /// The chart colour for [category], the same everywhere in the app.
  static Color color(BuildContext context, String category) {
    final palette = WealthColors.of(context).chart;
    var hash = 0;
    for (final unit in category.toLowerCase().codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return palette[hash % palette.length];
  }
}
