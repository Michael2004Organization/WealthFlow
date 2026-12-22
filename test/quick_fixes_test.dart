import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wealthflow/app/app_lifecycle_guard.dart';
import 'package:wealthflow/app/app_lock_screen.dart';
import 'package:wealthflow/app/app_shell.dart';
import 'package:wealthflow/app/wealthflow_app.dart';
import 'package:wealthflow/core/providers.dart';
import 'package:wealthflow/core/security/device_security.dart';
import 'package:wealthflow/core/security/secure_session_store.dart';
import 'package:wealthflow/features/auth/auth_controller.dart';
import 'package:wealthflow/features/auth/auth_page.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/amount_input.dart';
import 'package:wealthflow_core/finance/quick_entry.dart';
import 'package:wealthflow_core/finance/standing_order_schedule.dart';

final _now = DateTime.now();
final _thisMonth = DateTime(_now.year, _now.month);

Future<AppDatabase> _open() async {
  final database = AppDatabase.forTesting(NativeDatabase.memory());
  await database.createUser(
    UsersCompanion.insert(
      id: 'u',
      email: 'u@example.test',
      displayName: 'u',
      passwordHash: 'hash',
      passwordSalt: 'salt',
      createdAt: _now,
      updatedAt: _now,
    ),
  );
  await database.savePreferences(
    UserPreferencesCompanion.insert(userId: 'u', updatedAt: _now),
  );
  for (final id in ['giro', 'zweit']) {
    await database.saveAccount(
      AccountsCompanion.insert(
        id: id,
        userId: 'u',
        bankName: 'Bank',
        label: id,
        createdAt: _now,
        updatedAt: _now,
      ),
    );
  }
  return database;
}

StandingOrdersCompanion _order(
  String id,
  String account, {
  required DateTime start,
}) => StandingOrdersCompanion.insert(
  id: id,
  userId: 'u',
  accountId: account,
  amount: 100,
  dayOfMonth: 1,
  startDate: start,
  createdAt: _now,
  updatedAt: _now,
);

void main() {
  group('Konto mit Dauerauftrag löschen', () {
    test('beendet den Auftrag', () async {
      final database = await _open();
      addTearDown(database.close);
      await database.saveStandingOrder(
        _order('miete', 'giro', start: DateTime(_now.year, _now.month + 1)),
      );
      await database.deleteAccount('giro', 'u');
      final order = (await database.watchStandingOrders('u').first).single;
      expect(order.endDate, DateTime(_now.year, _now.month, _now.day));
    });

    test('ein nicht buchbarer Auftrag blockiert weder Konten noch andere '
        'Aufträge', () async {
      final database = await _open();
      addTearDown(database.close);
      final next = DateTime(_now.year, _now.month + 1);
      await database.saveStandingOrder(_order('a', 'giro', start: next));
      await database.saveStandingOrder(_order('b', 'zweit', start: next));
      await database.deleteAccount('giro', 'u');
      // As left behind by an older version: still running and now due.
      await database
          .update(database.standingOrders)
          .write(
            StandingOrdersCompanion(
              startDate: Value(_thisMonth),
              endDate: const Value(null),
            ),
          );
      final accounts = await database.watchAccounts('u').first;
      expect(accounts.map((account) => account.id), ['zweit']);
      final entries = await database.watchLedgerEntries('u').first;
      expect(entries.map((entry) => entry.accountId), ['zweit']);
      expect(
        (await database.watchErrorLogs().first).map((log) => log.source),
        contains('Dauerauftrag'),
      );
    });
  });

  test('ein geänderter Tag bucht im selben Monat nicht noch einmal', () {
    List<DateTime> dates(String interval, DateTime through) =>
        standingOrderDueDates(
          interval: interval,
          dayOfMonth: 20,
          start: DateTime(2026, 6),
          lastBooked: DateTime(2026, 6, 1),
          through: through,
        );
    expect(dates('monthly', DateTime(2026, 6, 25)), isEmpty);
    expect(dates('monthly', DateTime(2026, 7, 25)), [DateTime(2026, 7, 20)]);
    expect(
      nextStandingOrderDueDate(
        interval: 'yearly',
        dayOfMonth: 20,
        start: DateTime(2026, 6),
        lastBooked: DateTime(2026, 6, 1),
        after: DateTime(2026, 6, 10),
      ),
      DateTime(2027, 6, 20),
    );
  });

  test('ein einzelner Punkt trennt bei Geldbeträgen Tausender', () {
    expect(parseMoney('1.500'), 1500);
    expect(parseMoney('-12.000 €'), -12000);
    expect(parseMoney('1.500,50'), 1500.5);
    expect(parseMoney('12.50'), 12.5);
    expect(parseMoney('0.125'), 0.125);
    expect(parseMoney('1234.5'), 1234.5);
    expect(parseMoney('abc'), isNull);
    expect(parseMoney(null), isNull);
  });

  test('gestern ist auch nach der Zeitumstellung der Vortag', () {
    // Only fails in a time zone with daylight saving, e.g. Europe/Berlin.
    expect(
      parseQuickEntry('5 Bäcker gestern', today: DateTime(2026, 3, 30))?.date,
      DateTime(2026, 3, 29),
    );
  });

  testWidgets('die Sperre verdeckt offene Dialoge', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final digest = (await tester.runAsync(() => hashAppPin('4711')))!;
    late BuildContext page;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) {
            final database = AppDatabase.forTesting(NativeDatabase.memory());
            ref.onDispose(database.close);
            return database;
          }),
          appPinProvider.overrideWith(
            (ref) async => (hash: digest.hash, salt: digest.salt),
          ),
          lockDelayProvider.overrideWith((ref) async => Duration.zero),
        ],
        child: MaterialApp(
          builder: (_, child) => AppLifecycleGuard(child: child!),
          home: Builder(
            builder: (context) {
              page = context;
              return const Scaffold(body: Text('Inhalt'));
            },
          ),
        ),
      ),
    );
    await tester.pump();
    showDialog<void>(
      context: page,
      builder: (_) => const AlertDialog(content: Text('Geheimer Betrag')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Geheimer Betrag'), findsOneWidget);

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(AppLockScreen), findsOneWidget);
    expect(find.text('Geheimer Betrag'), findsNothing);

    await tester.enterText(find.byType(TextField), '4711');
    await tester.tap(find.text('Entsperren'));
    // The PIN is already loaded; its check runs in another isolate.
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 3)),
    );
    await tester.pump();
    expect(find.byType(AppLockScreen), findsNothing);
    expect(find.text('Geheimer Betrag'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Abmelden schließt offene Dialoge', (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final database = (await tester.runAsync(_open))!;
    addTearDown(() => tester.runAsync(database.close));
    final store = SecureSessionStore();
    await tester.runAsync(() => store.writeUserId('u'));
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(database),
        secureSessionStoreProvider.overrideWithValue(store),
      ],
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const WealthFlowApp(),
      ),
    );
    await settle();
    expect(find.byType(AppShell), findsOneWidget);
    showDialog<void>(
      context: tester.element(find.byType(AppShell)),
      builder: (_) => const AlertDialog(content: Text('Geheimer Betrag')),
    );
    await settle();
    expect(find.text('Geheimer Betrag'), findsOneWidget);

    unawaited(container.read(authControllerProvider.notifier).logout());
    await settle();
    expect(find.text('Geheimer Betrag'), findsNothing);
    expect(find.byType(AuthPage), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 5));
  });
}
