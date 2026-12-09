import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wealthflow/app/app_shell.dart';
import 'package:wealthflow/app/app_theme.dart';
import 'package:wealthflow/app/design.dart';
import 'package:wealthflow/core/providers.dart';
import 'package:wealthflow/core/security/secure_session_store.dart';
import 'package:wealthflow_core/database/app_database.dart';

const _userId = 'owner';

/// A household with an account, bookings, a standing order and a budget.
Future<AppDatabase> _seed(String themeMode) async {
  final database = AppDatabase.forTesting(NativeDatabase.memory());
  final now = DateTime.now();
  final created = now.toUtc();
  await database.createUser(
    UsersCompanion.insert(
      id: _userId,
      email: 'owner@example.test',
      displayName: 'Owner',
      passwordHash: 'hash',
      passwordSalt: 'salt',
      role: const Value('admin'),
      createdAt: created,
      updatedAt: created,
    ),
  );
  await database.savePreferences(
    UserPreferencesCompanion.insert(
      userId: _userId,
      themeMode: Value(themeMode),
      updatedAt: created,
    ),
  );
  await database.seedDefaultMasterData(_userId);
  await database.saveAccount(
    AccountsCompanion.insert(
      id: 'giro',
      userId: _userId,
      bankName: 'Bank',
      label: 'Giro',
      balance: const Value(2078.40),
      usageType: const Value('household'),
      createdAt: created,
      updatedAt: created,
    ),
  );
  final day = DateTime(now.year, now.month, now.day > 1 ? now.day - 1 : 1);
  await database.saveLedgerEntries([
    for (final (id, amount, income, category, merchant) in [
      ('salary', 3250.0, true, 'Gehalt', 'Arbeitgeber'),
      ('food', 54.20, false, 'Lebensmittel', 'Rewe'),
      ('fuel', 68.0, false, 'Tanken', 'Tankstelle'),
    ])
      LedgerEntriesCompanion.insert(
        id: id,
        userId: _userId,
        bookingDate: day,
        amount: amount,
        isIncome: Value(income),
        category: category,
        merchant: Value(merchant),
        accountId: const Value('giro'),
        createdAt: created,
        updatedAt: created,
      ),
  ]);
  await database.saveStandingOrder(
    StandingOrdersCompanion.insert(
      id: 'rent',
      userId: _userId,
      accountId: 'giro',
      amount: 820,
      category: const Value('Wohnen'),
      merchant: const Value('Miete'),
      dayOfMonth: 1,
      startDate: DateTime(now.year - 1, 1, 1),
      createdAt: created,
      updatedAt: created,
    ),
  );
  await database
      .into(database.categoryBudgets)
      .insert(
        CategoryBudgetsCompanion.insert(
          id: 'food-budget',
          userId: _userId,
          category: 'Lebensmittel',
          monthlyLimit: 450,
          startMonth: DateTime(now.year, now.month),
          createdAt: created,
          updatedAt: created,
        ),
      );
  return database;
}

const _out =
    'C:/Users/mz-ha/AppData/Local/Temp/claude/a3b86ba283c6be33/01019480-3bed-45c9-8170-9d0c0b0a0915/scratchpad/screens';

Future<void> _loadFonts() async {
  Future<void> family(String name, List<String> files) async {
    final loader = FontLoader(name);
    for (final file in files) {
      final bytes = File(file).readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }

  const fonts = 'assets/fonts';
  await family('Inter', [
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold'])
      '$fonts/Inter-$w.ttf',
  ]);
  await family('PlusJakartaSans', [
    for (final w in ['SemiBold', 'Bold', 'ExtraBold'])
      '$fonts/PlusJakartaSans-$w.ttf',
  ]);
  await family('JetBrainsMono', [
    for (final w in ['Regular', 'Medium', 'Bold'])
      '$fonts/JetBrainsMono-$w.ttf',
  ]);
  await family('Roboto', [
    'C:/Users/mz-ha/develop/flutter/bin/cache/artifacts/material_fonts/roboto-regular.ttf',
  ]);
  await family('MaterialIcons', [
    'C:/Users/mz-ha/develop/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
  ]);
}

Future<void> _addPortfolio(AppDatabase database) async {
  final created = DateTime.now().toUtc();
  await database.saveAccount(
    AccountsCompanion.insert(
      id: 'depot',
      userId: _userId,
      bankName: 'Trade Republic',
      label: 'Depot',
      balance: const Value(412.30),
      usageType: const Value('portfolio'),
      createdAt: created,
      updatedAt: created,
    ),
  );
  for (final (id, name, type, country, cur, qty, price, div, freq) in [
    (
      'o',
      'Realty Income',
      'Aktie',
      'USA',
      'USD',
      54.862,
      52.1,
      0.2715,
      'monatlich',
    ),
    (
      'world',
      'iShares Core MSCI World UCITS ETF',
      'ETF',
      'Irland',
      'EUR',
      31.4471,
      98.4,
      0.0,
      'jährlich',
    ),
    (
      'nestle',
      'Nestlé',
      'Aktie',
      'Schweiz',
      'CHF',
      12.0,
      81.2,
      3.05,
      'jährlich',
    ),
  ]) {
    await database.saveInvestment(
      InvestmentsCompanion.insert(
        id: id,
        userId: _userId,
        accountId: const Value('depot'),
        name: name,
        assetType: type,
        country: Value(country),
        instrumentCurrency: Value(cur),
        dividendCurrency: Value(cur),
        purchaseDate: DateTime(2025, 3, 1),
        purchasePrice: price * .9,
        quantity: qty.toDouble(),
        currentPrice: price,
        annualDividend: Value(div),
        dividendFrequency: Value(freq),
        dividendStartMonth: const Value(4),
        dividendWithholdingTaxRate: Value(
          country == 'USA'
              ? 15
              : country == 'Schweiz'
              ? 35
              : 0,
        ),
        createdAt: created,
        updatedAt: created,
      ),
    );
  }
}

Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  for (final (mode, size, label) in const [
    ('light', Size(1440, 900), 'pc'),
    ('light', Size(390, 1100), 'phone'),
    ('bento', Size(1440, 900), 'pc-bento'),
    ('terminal', Size(1440, 900), 'pc-terminal'),
    ('bento', Size(390, 1100), 'phone-bento'),
  ]) {
    testWidgets('screens $label', (tester) async {
      await _loadFonts();
      final database = await _seed(mode);
      await _addPortfolio(database);
      addTearDown(() => tester.runAsync(database.close));
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(database),
          currentUserIdProvider.overrideWithValue(_userId),
          secureSessionStoreProvider.overrideWithValue(SecureSessionStore()),
        ],
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        container.dispose();
        await tester.pump(const Duration(milliseconds: 100));
      });
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: UncontrolledProviderScope(
            container: container,
            child: Consumer(
              builder: (context, ref, _) {
                final design = ref.watch(designProvider);
                return MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: AppTheme.light(design),
                  darkTheme: AppTheme.dark(design),
                  themeMode: ref.watch(themeModeProvider),
                  home: const AppShell(),
                );
              },
            ),
          ),
        ),
      );
      if (label.contains('bento') || label.contains('terminal')) return;
      container.read(financeTabProvider.notifier).state = 1;
      container.read(shellIndexProvider.notifier).state = ShellPage.assets;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Anlage'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await _shot(tester, key, '$label-20-neu');
      await tester.tap(find.text('Wertpapier'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await _shot(tester, key, '$label-20b-editor');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Dividende je Stück *'),
        '0,2715',
      );
      await tester.ensureVisible(
        find.widgetWithText(TextFormField, 'Stückzahl *'),
      );
      await tester.pump();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Stückzahl *'),
        '54,862',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Kaufkurs je Stück *'),
        '52,10',
      );
      await tester.pump();
      await _shot(tester, key, '$label-20c-kauf');
      for (var i = 1; i <= 3; i++) {
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -600));
        await tester.pump(const Duration(milliseconds: 300));
        await _shot(tester, key, '$label-2$i-neu-scroll');
      }
      await tester.tap(find.text('Abbrechen').last);
      await tester.pump(const Duration(milliseconds: 500));
      final pages = <(String, void Function())>[
        (
          '02-haushalt',
          () => container.read(shellIndexProvider.notifier).state =
              ShellPage.household,
        ),
        (
          '03-konten',
          () {
            container.read(financeTabProvider.notifier).state = 0;
            container.read(shellIndexProvider.notifier).state =
                ShellPage.assets;
          },
        ),
        (
          '04-depot',
          () => container.read(financeTabProvider.notifier).state = 1,
        ),
        (
          '05-dividenden',
          () => container.read(financeTabProvider.notifier).state = 2,
        ),
        (
          '06-statistik',
          () => container.read(shellIndexProvider.notifier).state =
              ShellPage.statistics,
        ),
        (
          '07-rechner',
          () => container.read(shellIndexProvider.notifier).state =
              ShellPage.calculators,
        ),
        (
          '08-fahrzeuge',
          () => container.read(shellIndexProvider.notifier).state =
              ShellPage.vehicles,
        ),
        (
          '09-mehr',
          () {
            container.read(moreDestinationProvider.notifier).state = null;
            container.read(shellIndexProvider.notifier).state = ShellPage.more;
          },
        ),
        (
          '10-stammdaten',
          () => container.read(moreDestinationProvider.notifier).state =
              'masterData',
        ),
        (
          '11-einstellungen',
          () => container.read(moreDestinationProvider.notifier).state =
              'settings',
        ),
        (
          '12-budgets',
          () => container.read(moreDestinationProvider.notifier).state =
              'budgets',
        ),
      ];
      for (final (name, open) in pages) {
        open();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await _shot(tester, key, '$label-$name');
      }
    });
  }
}
