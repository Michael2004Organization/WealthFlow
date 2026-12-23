import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wealthflow/app/app_shell.dart';
import 'package:wealthflow/app/app_theme.dart';
import 'package:wealthflow/core/notifications/notification_service.dart';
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

Future<ProviderContainer> _pumpApp(
  WidgetTester tester,
  AppDatabase database,
  Size size,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(database),
      currentUserIdProvider.overrideWithValue(_userId),
      secureSessionStoreProvider.overrideWithValue(SecureSessionStore()),
      notificationServiceProvider.overrideWithValue(_SilentNotifications()),
    ],
  );
  // Unmount the app first so its stream listeners end; only then can the
  // database close without waiting for them.
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 100));
  });
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, _) {
          return MaterialApp(
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: ref.watch(themeModeProvider),
            home: const AppShell(),
          );
        },
      ),
    ),
  );
  // Streams from the database arrive over several frames.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return container;
}

/// No platform notifications in widget tests.
class _SilentNotifications extends NotificationService {
  @override
  Future<void> initialize() async {}

  @override
  Future<void> cancel(String id) async {}

  @override
  Future<void> schedule({
    required String id,
    required String title,
    required DateTime scheduledAt,
  }) async {}
}

Brightness _currentBrightness(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(AppShell))).brightness;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  for (final mode in ['light', 'dark']) {
    for (final size in const [Size(390, 844), Size(1440, 900)]) {
      testWidgets('all pages build in $mode at ${size.width.toInt()} px', (
        tester,
      ) async {
        final database = await _seed(mode);
        addTearDown(() => tester.runAsync(database.close));
        await _pumpApp(tester, database, size);

        expect(tester.takeException(), isNull);
        expect(
          _currentBrightness(tester),
          mode == 'light' ? Brightness.light : Brightness.dark,
        );
        // The cockpit's main figure is on the start page.
        expect(
          find.textContaining(RegExp('frei bis', caseSensitive: false)),
          findsWidgets,
        );
        expect(find.byTooltip('Beträge verbergen'), findsOneWidget);

        // Every main section builds without layout errors.
        final sections = size.width < 600
            ? const ['Konten', 'Haushalt', 'Mehr']
            : const [
                'Konten & Depot',
                'Haushalt',
                'Statistik',
                'Rechner',
                'Fahrzeuge',
                'Mehr',
              ];
        for (final section in sections) {
          await tester.tap(find.text(section).first);
          for (var i = 0; i < 10; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(tester.takeException(), isNull, reason: section);
        }
        {
          // Pages under "Mehr"; phones also reach the tools there.
          for (final page
              in size.width < 600
                  ? const [
                      'Statistik',
                      'Rechner',
                      'Fahrzeuge',
                      'Kalender',
                      'Budgets',
                      'Stammdaten',
                      'Account',
                    ]
                  : const ['Kalender', 'Budgets']) {
            await tester.tap(find.text(page).first);
            for (var i = 0; i < 10; i++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
            expect(tester.takeException(), isNull, reason: page);
            final back = find.byTooltip('Zurück');
            await tester.tap(
              back.evaluate().isNotEmpty ? back.first : find.text('Mehr').last,
            );
            await tester.pump(const Duration(milliseconds: 300));
          }
        }
      });
    }
  }

  testWidgets('the sidebar switches to dark and stores it', (tester) async {
    final database = await _seed('light');
    addTearDown(() => tester.runAsync(database.close));
    await _pumpApp(tester, database, const Size(1440, 900));
    expect(_currentBrightness(tester), Brightness.light);

    // The sidebar shows the three choices side by side.
    await tester.tap(find.byTooltip('Dunkel').first);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(_currentBrightness(tester), Brightness.dark);
    expect((await database.preferencesFor(_userId)).themeMode, 'dark');
    expect(tester.takeException(), isNull);
  });

  testWidgets('quick entry books on the household account, with undo', (
    tester,
  ) async {
    final database = await _seed('dark');
    addTearDown(() => tester.runAsync(database.close));
    await _pumpApp(tester, database, const Size(1440, 900));

    final field = find.widgetWithText(
      TextField,
      'Was ist passiert? z. B. „12,50 Bäcker bar“',
    );
    await tester.enterText(field, '12,50 Bäcker bar');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    var entries = (await tester.runAsync(
      () => database.watchLedgerEntries(_userId).first,
    ))!;
    final booked = entries.where((e) => e.merchant == 'Bäcker').single;
    expect(booked.amount, 12.5);
    expect(booked.isIncome, isFalse);
    expect(booked.paymentMethod, 'Bar');
    expect(booked.accountId, 'giro');
    expect(find.textContaining('Gebucht:'), findsOneWidget);

    await tester.tap(find.text('Rückgängig'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    entries = (await tester.runAsync(
      () => database.watchLedgerEntries(_userId).first,
    ))!;
    expect(entries.where((e) => e.merchant == 'Bäcker'), isEmpty);
  });

  testWidgets('Strg+K books, switches to dark and opens pages', (tester) async {
    final database = await _seed('dark');
    addTearDown(() => tester.runAsync(database.close));
    final container = await _pumpApp(tester, database, const Size(1440, 900));

    Future<void> command(String text) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, text);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await command('9,90 Kino');
    final entries = (await tester.runAsync(
      () => database.watchLedgerEntries(_userId).first,
    ))!;
    expect(entries.where((e) => e.merchant == 'Kino').single.amount, 9.9);

    await command('>papierkorb');
    await tester.pumpAndSettle();
    expect(container.read(moreDestinationProvider), 'trash');

    await command('ansicht dunkel');
    await tester.pumpAndSettle();
    expect(container.read(themeModeProvider), ThemeMode.dark);
    expect(tester.takeException(), isNull);
  });

  testWidgets('privacy button hides cockpit amounts', (tester) async {
    final database = await _seed('dark');
    addTearDown(() => tester.runAsync(database.close));
    await _pumpApp(tester, database, const Size(1440, 900));
    expect(find.text('•••• €'), findsNothing);

    await tester.tap(find.byTooltip('Beträge verbergen').first);
    await tester.pump();
    expect(find.textContaining('•••• €'), findsWidgets);
    // On the PC the button sits in the sidebar, on every page.
    expect(find.byTooltip('Beträge zeigen'), findsOneWidget);

    // The whole app, not only the cockpit.
    await tester.tap(find.text('Haushalt').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('•••• €'), findsWidgets);
    expect(find.textContaining(RegExp(r'[0-9],[0-9][0-9] €')), findsNothing);

    await tester.tap(find.byTooltip('Beträge zeigen').first);
    await tester.pump();
    expect(find.textContaining('•••• €'), findsNothing);
  });

  testWidgets('Strg+3 opens the household book', (tester) async {
    final database = await _seed('light');
    addTearDown(() => tester.runAsync(database.close));
    final container = await _pumpApp(tester, database, const Size(1440, 900));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 300));

    expect(container.read(shellIndexProvider), ShellPage.household);
    expect(tester.takeException(), isNull);
  });

  testWidgets('swiping a booking left deletes it, with undo', (tester) async {
    final database = await _seed('light');
    addTearDown(() => tester.runAsync(database.close));
    final container = await _pumpApp(tester, database, const Size(390, 844));
    container.read(shellIndexProvider.notifier).state = ShellPage.household;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tester.drag(find.text('Rewe'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Löschen'));
    // The delete reads the reminders from the database before it offers undo.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    Future<List<LedgerEntry>> entries() async => (await tester.runAsync(
      () => database.watchLedgerEntries(_userId).first,
    ))!;
    expect((await entries()).where((e) => e.id == 'food'), isEmpty);

    await tester.tap(find.text('Rückgängig'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect((await entries()).where((e) => e.id == 'food'), hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
