import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:wealthflow_core/finance/account_balance_math.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/amount_input.dart';

import '../../core/providers.dart';
import '../../core/widgets/bento.dart';
import '../../core/widgets/common_widgets.dart';
import '../../core/widgets/save_feedback.dart';

class VehiclesPage extends ConsumerWidget {
  const VehiclesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vehicles = ref.watch(vehiclesProvider);
    final costs =
        ref.watch(vehicleCostsProvider).valueOrNull ?? const <VehicleCost>[];
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Fahrzeuge',
                action: FilledButton.icon(
                  onPressed: () => showVehicleEditor(context, ref),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Fahrzeug'),
                ),
              ),
              Expanded(
                child: vehicles.when(
                  loading: () => const LoadingPlaceholder(),
                  error: (error, _) => LoadErrorMessage(
                    'Fahrzeuge konnten nicht geladen werden',
                    error: error,
                  ),
                  data: (items) {
                    if (items.isEmpty) {
                      return EmptyState(
                        icon: Icons.directions_car_rounded,
                        title: 'Noch kein Fahrzeug',
                        message:
                            'Lege ein Auto oder Motorrad an und erfasse anschließend Tanken, Wartung und weitere Kosten.',
                        action: FilledButton.icon(
                          onPressed: () => showVehicleEditor(context, ref),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Fahrzeug anlegen'),
                        ),
                      );
                    }
                    final total = costs.fold<double>(
                      0,
                      (sum, cost) => sum + cost.amount,
                    );
                    final fleetValue = items.fold<double>(
                      0,
                      (sum, vehicle) => sum + vehicle.currentValue,
                    );
                    final now = DateTime.now();
                    final thisYear = costs
                        .where((cost) => cost.bookingDate.year == now.year)
                        .toList();
                    final yearTotal = thisYear.fold<double>(
                      0,
                      (sum, cost) => sum + cost.amount,
                    );
                    final byCategory = <String, double>{};
                    for (final cost in thisYear) {
                      byCategory.update(
                        cost.category,
                        (sum) => sum + cost.amount,
                        ifAbsent: () => cost.amount,
                      );
                    }
                    final topCategory = byCategory.entries.isEmpty
                        ? null
                        : byCategory.entries.reduce(
                            (a, b) => b.value > a.value ? b : a,
                          );
                    return ListView(
                      children: [
                        HeroWithStats(
                          hero: HeroTile(
                            label: 'Aktueller Fuhrparkwert',
                            value: money(fleetValue),
                            children: [
                              HeroNote(
                                items.length == 1
                                    ? '1 Fahrzeug'
                                    : '${items.length} Fahrzeuge',
                              ),
                            ],
                          ),
                          stats: [
                            StatTile(
                              label: 'Kosten ${now.year}',
                              value: money(yearTotal),
                              sub: '${thisYear.length} Einträge',
                              tone: BentoTone.peach,
                            ),
                            StatTile(
                              label: 'Pro Monat',
                              value: money(yearTotal / now.month),
                              sub: 'Schnitt ${now.year}',
                            ),
                            StatTile(
                              label: 'Größter Posten',
                              value: topCategory == null
                                  ? '–'
                                  : money(topCategory.value),
                              sub: topCategory?.key ?? 'Noch keine Kosten',
                              tone: BentoTone.sky,
                            ),
                            StatTile(
                              label: 'Kosten gesamt',
                              value: money(total),
                              sub: '${costs.length} Einträge',
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final width = constraints.maxWidth < 700
                                ? constraints.maxWidth
                                : (constraints.maxWidth - 16) / 2;
                            return Wrap(
                              spacing: 16,
                              runSpacing: 16,
                              children: [
                                for (final vehicle in items)
                                  SizedBox(
                                    width: width,
                                    child: _VehicleCard(
                                      vehicle: vehicle,
                                      costs: costs
                                          .where(
                                            (cost) =>
                                                cost.vehicleId == vehicle.id,
                                          )
                                          .toList(),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                        if (costs.isNotEmpty) ...[
                          const SizedBox(height: 24),
                          BentoCard(
                            title: 'Letzte Kosten',
                            flush: true,
                            child: Column(
                              children: [
                                for (final cost in costs.take(12))
                                  _CostTile(
                                    cost: cost,
                                    vehicle: items
                                        .where(
                                          (item) => item.id == cost.vehicleId,
                                        )
                                        .firstOrNull,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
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
}

class _CostTile extends ConsumerWidget {
  const _CostTile({required this.cost, required this.vehicle});
  final VehicleCost cost;
  final Vehicle? vehicle;

  /// Costs entered in the household book are edited there; here they can
  /// only be deleted.
  bool get _fromHousehold => cost.id.startsWith('ledger:');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vehicle = this.vehicle;
    final canEdit = vehicle != null && !_fromHousehold;
    return ListTile(
      leading: const CircleAvatar(child: Icon(Icons.receipt_rounded)),
      title: Text(cost.category),
      subtitle: Text(
        '${DateFormat('dd.MM.yyyy').format(cost.bookingDate)}${cost.notes.isEmpty ? '' : ' · ${cost.notes}'}',
      ),
      onTap: canEdit
          ? () => showVehicleCostEditor(context, ref, vehicle, cost: cost)
          : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            money(cost.amount),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          PopupMenuButton<String>(
            tooltip: 'Aktionen',
            onSelected: (action) async {
              if (action == 'edit' && canEdit) {
                await showVehicleCostEditor(context, ref, vehicle, cost: cost);
              } else if (action == 'delete') {
                await _delete(context, ref);
              }
            },
            itemBuilder: (_) => [
              if (canEdit)
                const PopupMenuItem(value: 'edit', child: Text('Bearbeiten')),
              const PopupMenuItem(value: 'delete', child: Text('Löschen')),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    final confirmed = await confirmDelete(
      context,
      title: 'Kosten löschen?',
      message:
          '${cost.category} über ${money(cost.amount)} wird gelöscht. '
          'Die zugehörige Buchung im Haushaltsbuch wird ebenfalls entfernt '
          'und der Betrag dem Konto wieder gutgeschrieben.',
    );
    if (!confirmed || !context.mounted) return;
    await saveWithFeedback(
      context,
      () => ref.read(databaseProvider).deleteVehicleCost(cost.id, userId),
      failure: 'Löschen fehlgeschlagen',
      source: 'Fahrzeugkosten löschen',
    );
  }
}

class _VehicleCard extends ConsumerWidget {
  const _VehicleCard({required this.vehicle, required this.costs});
  final Vehicle vehicle;
  final List<VehicleCost> costs;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total = costs.fold<double>(0, (sum, cost) => sum + cost.amount);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  child: Icon(
                    vehicle.vehicleType == 'Motorrad'
                        ? Icons.two_wheeler_rounded
                        : Icons.directions_car_rounded,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${vehicle.make} ${vehicle.model}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '${vehicle.vehicleType} · ${vehicle.year}${vehicle.licensePlate.isEmpty ? '' : ' · ${vehicle.licensePlate}'}',
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (value) async {
                    if (value == 'edit') {
                      await showVehicleEditor(context, ref, vehicle: vehicle);
                      return;
                    }
                    if (value == 'delete') {
                      final confirmed = await confirmDelete(
                        context,
                        title: 'Fahrzeug löschen?',
                        message:
                            'Das Fahrzeug wird aus deiner Übersicht entfernt.',
                      );
                      if (!context.mounted || !confirmed) return;
                      final userId = ref.read(currentUserIdProvider);
                      if (userId != null && context.mounted) {
                        await saveWithFeedback(
                          context,
                          () => ref
                              .read(databaseProvider)
                              .deleteVehicle(vehicle.id, userId),
                          failure: 'Löschen fehlgeschlagen',
                          source: 'Fahrzeug löschen',
                        );
                      }
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Bearbeiten')),
                    PopupMenuItem(value: 'delete', child: Text('Löschen')),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              money(vehicle.currentValue),
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            Text(
              'Aktueller Wert · Kaufpreis ${money(vehicle.purchasePrice)}'
              '${vehicle.purchaseDate == null ? '' : ' · Kauf ${DateFormat('dd.MM.yyyy').format(vehicle.purchaseDate!)}'}',
            ),
            const SizedBox(height: 4),
            Text(
              '${costs.length} Kosteneinträge (${money(total)}) · ${vehicle.fuelType} · ${vehicle.tankCapacity.toStringAsFixed(0)} l',
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: () => showVehicleCostEditor(context, ref, vehicle),
              icon: const Icon(Icons.add_card_rounded),
              label: const Text('Kosten erfassen'),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showVehicleEditor(
  BuildContext context,
  WidgetRef ref, {
  Vehicle? vehicle,
}) async {
  final result = await showDialog<VehiclesCompanion>(
    context: context,
    builder: (_) => _VehicleEditor(vehicle: vehicle),
  );
  if (result != null && context.mounted) {
    await saveWithFeedback(
      context,
      () => ref.read(databaseProvider).saveVehicle(result),
      source: 'Fahrzeug speichern',
    );
  }
}

class _VehicleEditor extends StatefulWidget {
  const _VehicleEditor({this.vehicle});
  final Vehicle? vehicle;
  @override
  State<_VehicleEditor> createState() => _VehicleEditorState();
}

class _VehicleEditorState extends State<_VehicleEditor> {
  final _key = GlobalKey<FormState>();
  late final _make = TextEditingController(text: widget.vehicle?.make);
  late final _model = TextEditingController(text: widget.vehicle?.model);
  late final _plate = TextEditingController(text: widget.vehicle?.licensePlate);
  late final _year = TextEditingController(
    text: widget.vehicle?.year.toString() ?? DateTime.now().year.toString(),
  );
  late final _tank = TextEditingController(
    text: widget.vehicle?.tankCapacity.toString() ?? '50',
  );
  late final _purchasePrice = TextEditingController(
    text: widget.vehicle?.purchasePrice.toString() ?? '0',
  );
  late final _currentValue = TextEditingController(
    text: widget.vehicle?.currentValue.toString() ?? '0',
  );
  late String _type = widget.vehicle?.vehicleType ?? 'Auto';
  late String _fuel = widget.vehicle?.fuelType ?? 'Benzin';
  late DateTime _purchaseDate = widget.vehicle?.purchaseDate ?? DateTime.now();
  @override
  void dispose() {
    _make.dispose();
    _model.dispose();
    _plate.dispose();
    _year.dispose();
    _tank.dispose();
    _purchasePrice.dispose();
    _currentValue.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    title: Text(
      widget.vehicle == null ? 'Fahrzeug anlegen' : 'Fahrzeug bearbeiten',
    ),
    content: SizedBox(
      width: (MediaQuery.sizeOf(context).width - 80).clamp(280.0, 520.0),
      child: Form(
        key: _key,
        child: SingleChildScrollView(
          child: Column(
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'Auto',
                    icon: Icon(Icons.directions_car_rounded),
                    label: Text('Auto'),
                  ),
                  ButtonSegment(
                    value: 'Motorrad',
                    icon: Icon(Icons.two_wheeler_rounded),
                    label: Text('Motorrad'),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (value) =>
                    setState(() => _type = value.first),
              ),
              const SizedBox(height: 16),
              _responsiveFields([
                _requiredField(_make, 'Marke'),
                _requiredField(_model, 'Modell'),
              ]),
              const SizedBox(height: 12),
              _responsiveFields([
                TextFormField(
                  controller: _purchasePrice,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Kaufpreis',
                    suffixText: '€',
                  ),
                  validator: (value) =>
                      (_number(value) ?? -1) < 0 ? 'Ungültig' : null,
                ),
                TextFormField(
                  controller: _currentValue,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Aktueller Wert',
                    suffixText: '€',
                  ),
                  validator: (value) =>
                      (_number(value) ?? -1) < 0 ? 'Ungültig' : null,
                ),
              ]),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _pickPurchaseDate,
                  icon: const Icon(Icons.calendar_month_rounded),
                  label: Text(
                    'Kaufdatum: ${DateFormat('dd.MM.yyyy').format(_purchaseDate)}',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _plate,
                decoration: const InputDecoration(labelText: 'Kennzeichen'),
              ),
              const SizedBox(height: 12),
              _responsiveFields([
                TextFormField(
                  controller: _year,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Baujahr'),
                  validator: (value) {
                    final year = int.tryParse(value ?? '');
                    return year == null ||
                            year < 1886 ||
                            year > DateTime.now().year + 1
                        ? 'Ungültig'
                        : null;
                  },
                ),
                SearchableDropdownButtonFormField<String>(
                  initialValue: _fuel,
                  decoration: const InputDecoration(labelText: 'Kraftstoff'),
                  items:
                      const [
                            'Benzin',
                            'Diesel',
                            'Elektro',
                            'Hybrid',
                            'Gas',
                            'Sonstiges',
                          ]
                          .map(
                            (v) => DropdownMenuItem(value: v, child: Text(v)),
                          )
                          .toList(),
                  onChanged: (value) => _fuel = value ?? 'Benzin',
                ),
                TextFormField(
                  controller: _tank,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Tank / Akku'),
                  validator: (value) =>
                      _number(value) == null ? 'Ungültig' : null,
                ),
              ]),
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

  Widget _responsiveFields(List<Widget> fields) {
    final compact = MediaQuery.sizeOf(context).width < 620;
    if (compact) {
      return Column(
        children: [
          for (var index = 0; index < fields.length; index++) ...[
            fields[index],
            if (index < fields.length - 1) const SizedBox(height: 12),
          ],
        ],
      );
    }
    return Row(
      children: [
        for (var index = 0; index < fields.length; index++) ...[
          Expanded(child: fields[index]),
          if (index < fields.length - 1) const SizedBox(width: 12),
        ],
      ],
    );
  }

  Widget _requiredField(TextEditingController controller, String label) =>
      TextFormField(
        controller: controller,
        decoration: InputDecoration(labelText: label),
        validator: (value) =>
            (value?.trim().isEmpty ?? true) ? 'Pflichtfeld' : null,
      );
  double? _number(String? value) => parseMoney(value);
  Future<void> _pickPurchaseDate() async {
    final selected = await showDatePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      initialDate: _purchaseDate,
    );
    if (selected != null) setState(() => _purchaseDate = selected);
  }

  void _save() {
    if (!(_key.currentState?.validate() ?? false)) return;
    final userId = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(currentUserIdProvider);
    if (userId == null) return;
    final now = DateTime.now().toUtc();
    Navigator.pop(
      context,
      VehiclesCompanion.insert(
        id: widget.vehicle?.id ?? const Uuid().v4(),
        userId: userId,
        vehicleType: _type,
        make: _make.text.trim(),
        model: _model.text.trim(),
        licensePlate: Value(_plate.text.trim().toUpperCase()),
        year: int.parse(_year.text),
        fuelType: Value(_fuel),
        tankCapacity: Value(_number(_tank.text) ?? 0),
        purchasePrice: Value(_number(_purchasePrice.text) ?? 0),
        currentValue: Value(_number(_currentValue.text) ?? 0),
        purchaseDate: Value(_purchaseDate),
        createdAt: widget.vehicle?.createdAt ?? now,
        updatedAt: now,
      ),
    );
  }
}

Future<void> showVehicleCostEditor(
  BuildContext context,
  WidgetRef ref,
  Vehicle vehicle, {
  VehicleCost? cost,
}) async {
  final accounts = ref.read(accountsProvider).valueOrNull ?? const <Account>[];
  final investments =
      ref.read(investmentsProvider).valueOrNull ?? const <Investment>[];
  final physicalAssets =
      ref.read(physicalAssetsProvider).valueOrNull ?? const <PhysicalAsset>[];
  final eligibleAccounts = householdAccounts(
    accounts,
    investments: investments,
    physicalAssets: physicalAssets,
  );
  final userId = ref.read(currentUserIdProvider);
  final existingLedger = cost == null || userId == null
      ? null
      : await ref
            .read(databaseProvider)
            .vehicleCostLedgerEntry(userId, cost.id);
  final preferredId =
      existingLedger?.accountId ??
      ref.read(preferencesProvider).valueOrNull?.selectedHouseholdAccountId;
  if (!context.mounted) return;
  final result = await showDialog<_VehicleCostSubmission>(
    context: context,
    builder: (_) => _CostEditor(
      vehicle: vehicle,
      accounts: eligibleAccounts,
      preferredAccountId: preferredId,
      cost: cost,
    ),
  );
  if (result != null && context.mounted) {
    await saveWithFeedback(
      context,
      () => ref
          .read(databaseProvider)
          .saveVehicleCostWithLedger(result.cost, result.ledger),
      source: 'Fahrzeugkosten speichern',
    );
  }
}

class _VehicleCostSubmission {
  const _VehicleCostSubmission({required this.cost, required this.ledger});

  final VehicleCostsCompanion cost;
  final LedgerEntriesCompanion ledger;
}

class _CostEditor extends StatefulWidget {
  const _CostEditor({
    required this.vehicle,
    required this.accounts,
    required this.preferredAccountId,
    this.cost,
  });
  final Vehicle vehicle;
  final List<Account> accounts;
  final String? preferredAccountId;
  final VehicleCost? cost;
  @override
  State<_CostEditor> createState() => _CostEditorState();
}

class _CostEditorState extends State<_CostEditor> {
  final _key = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: widget.cost == null ? '' : formatAmountInput(widget.cost!.amount),
  );
  late final _odometer = TextEditingController(
    text: widget.cost?.odometer == null
        ? ''
        : formatAmountInput(widget.cost!.odometer!),
  );
  late final _notes = TextEditingController(text: widget.cost?.notes ?? '');
  late String _category = widget.cost?.category ?? 'Tanken';
  late DateTime _date = widget.cost?.bookingDate ?? DateTime.now();
  late String? _accountId =
      widget.accounts
          .where((account) => account.id == widget.preferredAccountId)
          .firstOrNull
          ?.id ??
      widget.accounts.firstOrNull?.id;
  @override
  void dispose() {
    _amount.dispose();
    _odometer.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    title: Text(
      '${widget.cost == null ? 'Kosten' : 'Kosten bearbeiten'} · ${widget.vehicle.make} ${widget.vehicle.model}',
    ),
    content: SizedBox(
      width: (MediaQuery.sizeOf(context).width - 80).clamp(280.0, 480.0),
      child: Form(
        key: _key,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SearchableDropdownButtonFormField<String>(
                initialValue: _accountId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Haushaltskonto',
                  prefixIcon: Icon(Icons.account_balance_rounded),
                ),
                items: widget.accounts
                    .map(
                      (account) => DropdownMenuItem(
                        value: account.id,
                        child: Text(
                          account.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                validator: (value) => value == null
                    ? 'Bitte zuerst ein freies Haushaltskonto wählen.'
                    : null,
                onChanged: (value) => _accountId = value,
              ),
              const SizedBox(height: 12),
              SearchableDropdownButtonFormField<String>(
                initialValue: _category,
                decoration: const InputDecoration(labelText: 'Kostenart'),
                items:
                    const [
                          'Tanken',
                          'Laden',
                          'Reparatur',
                          'Wartung',
                          'TÜV',
                          'Versicherung',
                          'Steuer',
                          'Reifen',
                          'Ölwechsel',
                          'Sonstiges',
                        ]
                        .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                        .toList(),
                onChanged: (value) => _category = value ?? 'Sonstiges',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Betrag',
                  prefixText: '€ ',
                ),
                validator: (value) =>
                    (_number(value) ?? 0) <= 0 ? 'Ungültiger Betrag' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _odometer,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Kilometerstand (optional)',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notes,
                decoration: const InputDecoration(labelText: 'Notizen'),
                maxLines: 2,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_month_rounded),
                label: Text(DateFormat('dd.MM.yyyy').format(_date)),
              ),
              const SizedBox(height: 12),
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.receipt_long_rounded),
                title: Text('Mit Haushaltsbuch verknüpft'),
                subtitle: Text(
                  'Die Fahrzeugkosten werden automatisch als Ausgabe erfasst.',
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
  double? _number(String? value) => parseMoney(value);
  Future<void> _pickDate() async {
    final value = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDate: _date,
    );
    if (value != null) setState(() => _date = value);
  }

  void _save() {
    if (!(_key.currentState?.validate() ?? false)) return;
    final userId = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(currentUserIdProvider);
    if (userId == null) return;
    final now = DateTime.now().toUtc();
    final costId = widget.cost?.id ?? const Uuid().v4();
    final ledgerId = const Uuid().v4();
    final amount = _number(_amount.text) ?? 0;
    Navigator.pop(
      context,
      _VehicleCostSubmission(
        cost: VehicleCostsCompanion.insert(
          id: costId,
          userId: userId,
          vehicleId: widget.vehicle.id,
          bookingDate: _date,
          category: _category,
          amount: amount,
          odometer: Value(_number(_odometer.text)),
          notes: Value(_notes.text.trim()),
          createdAt: widget.cost?.createdAt ?? now,
          updatedAt: now,
        ),
        ledger: LedgerEntriesCompanion.insert(
          id: ledgerId,
          userId: userId,
          bookingDate: _date,
          amount: amount,
          category: _category == 'Tanken' || _category == 'Laden'
              ? _category
              : widget.vehicle.vehicleType,
          merchant: Value('${widget.vehicle.make} ${widget.vehicle.model}'),
          description: Value(
            _notes.text.trim().isEmpty
                ? _category
                : '$_category · ${_notes.text.trim()}',
          ),
          sourceType: const Value('vehicle'),
          sourceId: Value(costId),
          vehicleId: Value(widget.vehicle.id),
          accountId: Value(_accountId ?? ''),
          createdAt: now,
          updatedAt: now,
        ),
      ),
    );
  }
}
