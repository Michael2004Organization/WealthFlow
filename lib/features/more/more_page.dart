import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/app_theme.dart';
import '../../app/app_version.dart';
import '../../core/providers.dart';
import '../../core/widgets/common_widgets.dart';
import '../calendar/calendar_page.dart';
import '../household/budgets_page.dart';
import '../household/cashflow_page.dart';
import '../household/savings_goals_page.dart';
import '../household/standing_orders_page.dart';
import '../household/subscriptions_page.dart';
import '../reminders/reminders_page.dart';
import '../search/search_page.dart';
import '../settings/settings_page.dart';
import '../settings/master_data_page.dart';
import '../settings/administration_page.dart';
import 'trash_page.dart';

class MorePage extends ConsumerStatefulWidget {
  const MorePage({super.key});
  @override
  ConsumerState<MorePage> createState() => _MorePageState();
}

class _MorePageState extends ConsumerState<MorePage> {
  String _sortMode = 'default';
  final List<String> _customOrder = const [
    'statistics',
    'calculators',
    'vehicles',
    'budgets',
    'calendar',
    'cashflow',
    'savingsGoals',
    'standingOrders',
    'reminders',
    'search',
    'masterData',
    'settings',
    'administration',
  ].toList();
  String? _loadedForUser;

  static const _destinations = [
    _MoreDestination(
      'statistics',
      'Statistik',
      'Auswertungen und Verläufe',
      Icons.query_stats_rounded,
      null,
      shellIndex: ShellPage.statistics,
      phoneOnly: true,
    ),
    _MoreDestination(
      'calculators',
      'Rechner',
      'Sparplan, Entnahme und Preisvergleich',
      Icons.calculate_rounded,
      null,
      shellIndex: ShellPage.calculators,
      phoneOnly: true,
    ),
    _MoreDestination(
      'vehicles',
      'Fahrzeuge',
      'Fahrzeuge und ihre Kosten',
      Icons.directions_car_rounded,
      null,
      shellIndex: ShellPage.vehicles,
      phoneOnly: true,
    ),
    _MoreDestination(
      'budgets',
      'Budgets',
      'Monatliche Grenzen je Kategorie',
      Icons.donut_large_rounded,
      BudgetsPage(),
    ),
    _MoreDestination(
      'calendar',
      'Kalender',
      'Buchungen, Fälliges und Dividenden je Tag',
      Icons.calendar_month_rounded,
      CalendarPage(),
    ),
    _MoreDestination(
      'cashflow',
      'Cashflow-Vorschau',
      'Wie sich dein Kontostand entwickelt',
      Icons.show_chart_rounded,
      CashflowPage(),
    ),
    _MoreDestination(
      'savingsGoals',
      'Sparziele',
      'Worauf du sparst und was dafür nötig ist',
      Icons.flag_rounded,
      SavingsGoalsPage(),
    ),
    _MoreDestination(
      'subscriptions',
      'Abos & Verträge',
      'Was regelmäßig abgeht und wer teurer wurde',
      Icons.autorenew_rounded,
      SubscriptionsPage(),
    ),
    _MoreDestination(
      'standingOrders',
      'Daueraufträge',
      'Miete, Gehalt und Sparpläne ohne festes Ende',
      Icons.event_repeat_rounded,
      StandingOrdersPage(),
    ),
    _MoreDestination(
      'reminders',
      'Erinnerungen',
      'Termine und Benachrichtigungen',
      Icons.notifications_active_rounded,
      RemindersPage(),
    ),
    _MoreDestination(
      'search',
      'Suche',
      'Buchungen, Positionen, Konten und Fahrzeuge',
      Icons.manage_search_rounded,
      null,
    ),
    _MoreDestination(
      'masterData',
      'Stammdaten',
      'Kategorien, Händler, Länder und Quellensteuer',
      Icons.list_alt_rounded,
      MasterDataPage(),
    ),
    _MoreDestination(
      'trash',
      'Papierkorb',
      'Gelöschte Buchungen und Wertpapiere wiederherstellen',
      Icons.delete_outline_rounded,
      TrashPage(),
    ),
    _MoreDestination(
      'settings',
      'Account',
      'Profil, Darstellung und Server',
      Icons.settings_rounded,
      SettingsPage(),
    ),
    _MoreDestination(
      'administration',
      'Administration',
      'Benutzerrollen und Portfolio-Stammdaten',
      Icons.admin_panel_settings_rounded,
      AdministrationPage(),
      adminOnly: true,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final isAdmin = ref.watch(isAdminProvider);
    final userId = ref.watch(currentUserIdProvider);
    if (userId != null && _loadedForUser != userId) {
      _loadedForUser = userId;
      Future<void>.microtask(() => _loadLayout(userId));
    }
    final phone = MediaQuery.sizeOf(context).width < 900;
    bool visible(_MoreDestination destination) =>
        (!destination.adminOnly || isAdmin) &&
        (!destination.phoneOnly || phone);
    final selectedKey = ref.watch(moreDestinationProvider);
    _MoreDestination? selected;
    for (final destination in _destinations.where(
      (destination) => destination.page != null && visible(destination),
    )) {
      if (destination.key == selectedKey) selected = destination;
    }
    if (selected != null) {
      return Column(
        children: [
          Material(
            color: Colors.transparent,
            child: SafeArea(
              bottom: false,
              child: ListTile(
                leading: IconButton(
                  onPressed: () =>
                      ref.read(moreDestinationProvider.notifier).state = null,
                  icon: const Icon(Icons.arrow_back_rounded),
                  tooltip: 'Zurück',
                ),
                title: Text(
                  selected.label,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ),
          Expanded(child: selected.page!),
        ],
      );
    }
    final destinations = _destinations.where(visible).toList();
    if (_sortMode == 'name') {
      destinations.sort(
        (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
      );
    } else if (_sortMode == 'custom') {
      destinations.sort(
        (a, b) =>
            _customOrder.indexOf(a.key).compareTo(_customOrder.indexOf(b.key)),
      );
    }
    return SingleChildScrollView(
      padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 16 : 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Mehr',
                action: PopupMenuButton<String>(
                  tooltip: 'Reihenfolge',
                  icon: const Icon(Icons.sort_rounded),
                  initialValue: _sortMode,
                  onSelected: (value) {
                    setState(() => _sortMode = value);
                    _persistLayout();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'default', child: Text('Standard')),
                    PopupMenuItem(value: 'name', child: Text('Alphabetisch')),
                    PopupMenuItem(value: 'custom', child: Text('Eigene')),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth < 650
                      ? constraints.maxWidth
                      : (constraints.maxWidth - 16) / 2;
                  return Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: [
                      for (final indexed in destinations.indexed)
                        SizedBox(
                          width: width,
                          child: Card(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(
                                AppTheme.radiusCard,
                              ),
                              onTap: () => _open(indexed.$2),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Row(
                                  children: [
                                    IconTile(icon: indexed.$2.icon, size: 46),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            indexed.$2.label,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            indexed.$2.subtitle,
                                            style: Theme.of(
                                              context,
                                            ).textTheme.bodySmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (_sortMode == 'custom')
                                      Column(
                                        children: [
                                          IconButton(
                                            tooltip: 'Nach oben',
                                            onPressed: indexed.$1 == 0
                                                ? null
                                                : () => _moveDestination(
                                                    indexed.$2.key,
                                                    destinations[indexed.$1 - 1]
                                                        .key,
                                                  ),
                                            icon: const Icon(
                                              Icons.keyboard_arrow_up_rounded,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Nach unten',
                                            onPressed:
                                                indexed.$1 ==
                                                    destinations.length - 1
                                                ? null
                                                : () => _moveDestination(
                                                    indexed.$2.key,
                                                    destinations[indexed.$1 + 1]
                                                        .key,
                                                  ),
                                            icon: const Icon(
                                              Icons.keyboard_arrow_down_rounded,
                                            ),
                                          ),
                                        ],
                                      )
                                    else
                                      const Icon(Icons.chevron_right_rounded),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 24),
              Text(
                'WealthFlow $appVersion',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: WealthColors.of(context).muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _open(_MoreDestination destination) {
    final shellIndex = destination.shellIndex;
    if (destination.key == 'search') {
      showSearchOverlay(context, ref);
    } else if (shellIndex != null) {
      selectShellDestination(ref, shellIndex);
    } else {
      ref.read(moreDestinationProvider.notifier).state = destination.key;
    }
  }

  void _moveDestination(String key, String targetKey) {
    setState(() {
      final oldIndex = _customOrder.indexOf(key);
      final newIndex = _customOrder.indexOf(targetKey);
      final item = _customOrder.removeAt(oldIndex);
      _customOrder.insert(newIndex, item);
      _sortMode = 'custom';
    });
    _persistLayout();
  }

  Future<void> _loadLayout(String userId) async {
    final preferences = await SharedPreferences.getInstance();
    final storedOrder = preferences.getStringList('more.cardOrder.$userId');
    if (!mounted || _loadedForUser != userId) return;
    setState(() {
      _sortMode = preferences.getString('more.sortMode.$userId') ?? 'default';
      if (storedOrder != null) {
        _customOrder
          ..clear()
          ..addAll(storedOrder.where(_customOrderDefaults.contains))
          ..addAll(
            _customOrderDefaults.where((key) => !storedOrder.contains(key)),
          );
      }
    });
  }

  Future<void> _persistLayout() async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('more.sortMode.$userId', _sortMode);
    await preferences.setStringList('more.cardOrder.$userId', _customOrder);
  }

  static const _customOrderDefaults = [
    'statistics',
    'calculators',
    'vehicles',
    'budgets',
    'cashflow',
    'savingsGoals',
    'standingOrders',
    'reminders',
    'search',
    'masterData',
    'settings',
    'administration',
  ];
}

class _MoreDestination {
  const _MoreDestination(
    this.key,
    this.label,
    this.subtitle,
    this.icon,
    this.page, {
    this.adminOnly = false,
    this.shellIndex,
    this.phoneOnly = false,
  });
  final String key;
  final String label;
  final String subtitle;
  final IconData icon;
  final Widget? page;
  final bool adminOnly;

  /// Opens this shell page instead of a nested [page].
  final int? shellIndex;
  final bool phoneOnly;
}
