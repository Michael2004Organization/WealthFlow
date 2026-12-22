import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/account_balance_math.dart';
import 'package:wealthflow_core/finance/portfolio_tax_summary.dart';

final _now = DateTime.now();
final _today = DateTime(_now.year, _now.month, _now.day);
DateTime _daysAgo(int days) =>
    DateTime(_today.year, _today.month, _today.day - days);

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
  return database;
}

Future<void> _account(
  AppDatabase database,
  String id,
  String usage, {
  double balance = 1000,
  DateTime? from,
}) => database.saveAccount(
  AccountsCompanion.insert(
    id: id,
    userId: 'u',
    bankName: 'Bank',
    label: id,
    usageType: Value(usage),
    balance: Value(balance),
    availableBalance: Value(balance),
    createdAt: _daysAgo(200),
    updatedAt: _daysAgo(200),
  ),
  balanceEffectiveAt: from ?? _daysAgo(100),
);

/// A depot with 1.000 € and 10 pieces bought for 50 € each.
Future<void> _depot(AppDatabase database) async {
  await _account(database, 'depot', 'portfolio');
  await database.saveInvestment(
    InvestmentsCompanion.insert(
      id: 'aktie',
      userId: 'u',
      accountId: const Value('depot'),
      name: 'Aktie',
      assetType: 'Aktie',
      instrumentCurrency: const Value('EUR'),
      dividendCurrency: const Value('EUR'),
      purchaseDate: _daysAgo(50),
      purchasePrice: 50,
      quantity: 0,
      currentPrice: 50,
      createdAt: _now,
      updatedAt: _now,
    ),
  );
  await _buy(database, 'kauf', 10, _daysAgo(50));
}

Future<void> _buy(
  AppDatabase database,
  String id,
  double quantity,
  DateTime date,
) => database.recordInvestmentPurchase(
  userId: 'u',
  investmentId: 'aktie',
  purchaseDate: date,
  purchasePrice: 50,
  quantity: quantity,
  fees: 0,
  buy: true,
  id: id,
);

LedgerEntriesCompanion _entry(
  String id,
  String account,
  double amount, {
  bool income = false,
  String type = 'manual',
  String source = '',
  String series = '',
  String vehicle = '',
}) => LedgerEntriesCompanion.insert(
  id: id,
  userId: 'u',
  bookingDate: _daysAgo(1),
  amount: amount,
  isIncome: Value(income),
  category: 'Sonstiges',
  accountId: Value(account),
  sourceType: Value(type),
  sourceId: Value(source),
  recurrenceId: Value(series),
  vehicleId: Value(vehicle),
  createdAt: _now,
  updatedAt: _now,
);

Future<Account> _read(AppDatabase database, String id) => (database.select(
  database.accounts,
)..where((row) => row.id.equals(id))).getSingle();

Future<Investment> _position(AppDatabase database) =>
    database.select(database.investments).getSingle();

/// Stored and displayed balance, which must always agree.
Future<double> _balance(AppDatabase database, String id) async {
  final account = await _read(database, id);
  final shown = accountBalanceAt(
    account: account,
    date: DateTime.now(),
    histories: await database.select(database.accountBalanceHistories).get(),
    entries: await (database.select(
      database.ledgerEntries,
    )..where((row) => row.deletedAt.isNull())).get(),
    investments: await database.select(database.investments).get(),
    purchases: await (database.select(
      database.investmentPurchases,
    )..where((row) => row.deletedAt.isNull())).get(),
    sales: await database.watchPortfolioSales('u').first,
    receipts: await database.select(database.dividendReceipts).get(),
  );
  expect(shown, closeTo(account.balance, 1e-6), reason: 'angezeigter Stand');
  return account.balance;
}

void main() {
  late AppDatabase database;
  setUp(() async => database = await _open());
  tearDown(() => database.close());

  test('Position mit Teilverkauf löschen und wiederherstellen', () async {
    await _depot(database);
    await database.sellInvestment(
      userId: 'u',
      investmentId: 'aktie',
      quantity: 5,
      pricePerUnit: 50,
      fees: 0,
      soldAt: _daysAgo(20),
    );
    // 1000 - 500 + 250
    expect(await _balance(database, 'depot'), closeTo(750, 1e-6));

    await database.deleteInvestment('aktie', 'u');
    // The five held pieces are taken back, the sold ones stay sold.
    expect(await _balance(database, 'depot'), closeTo(1000, 1e-6));
    expect(
      investmentSharesAt(
        investment: await _position(database),
        date: _now,
        purchases: await database.select(database.investmentPurchases).get(),
        sales: await database.select(database.portfolioSales).get(),
      ),
      0,
    );

    await database.restoreInvestment('aktie', 'u');
    expect(await _balance(database, 'depot'), closeTo(750, 1e-6));
    expect((await _position(database)).quantity, 5);
  });

  test('komplett verkaufte Position zählt weiter im Kontostand', () async {
    await _depot(database);
    await database.sellInvestment(
      userId: 'u',
      investmentId: 'aktie',
      quantity: 10,
      pricePerUnit: 50,
      fees: 0,
      soldAt: _daysAgo(20),
    );
    expect(await _balance(database, 'depot'), closeTo(1000, 1e-6));
  });

  test('Dividende aufs Depotkonto erscheint im Kontostand', () async {
    await _depot(database);
    await database.receiveDividend(
      userId: 'u',
      investment: await _position(database),
      accountId: 'depot',
      dueDate: _daysAgo(10),
      amount: 50,
    );
    expect(await _balance(database, 'depot'), closeTo(550, 1e-6));
    final receipt = await database
        .select(database.dividendReceipts)
        .getSingle();
    await database.undoDividendReceipt(receipt.id, 'u');
    expect(await _balance(database, 'depot'), closeTo(500, 1e-6));
  });

  group('alter Kontostand', () {
    test('nachgetragen lässt den heutigen stehen', () async {
      await _account(
        database,
        'giro',
        'household',
        balance: 800,
        from: _daysAgo(5),
      );
      await database.saveAccountBalanceHistory(
        userId: 'u',
        accountId: 'giro',
        effectiveAt: _daysAgo(60),
        balance: 300,
        availableBalance: 300,
      );
      expect(await _balance(database, 'giro'), 800);
      expect((await _read(database, 'giro')).availableBalance, 800);
    });

    test('gelöscht führt auf den vorherigen zurück', () async {
      await _account(database, 'giro', 'household');
      await database.saveAccountBalanceHistory(
        userId: 'u',
        accountId: 'giro',
        effectiveAt: _daysAgo(5),
        balance: 9999,
        availableBalance: 9999,
      );
      expect(await _balance(database, 'giro'), 9999);
      final wrong =
          (await database.select(database.accountBalanceHistories).get())
              .firstWhere((row) => row.balance == 9999);
      await database.deleteAccountBalanceHistory(wrong.id, 'u');
      expect(await _balance(database, 'giro'), 1000);
    });
  });

  group('Umbuchung aufs Depotkonto', () {
    Future<void> transfer() => database.saveLedgerEntries([
      _entry('raus', 'giro', 100, type: 'transfer', source: 't'),
      _entry('rein', 'depot', 100, income: true, type: 'transfer', source: 't'),
    ]);

    test('bucht beide Seiten, das Depot bleibt Depot', () async {
      await _account(database, 'giro', 'household');
      await _depot(database);
      await transfer();
      expect(await _balance(database, 'giro'), 900);
      expect(await _balance(database, 'depot'), 600);
      expect((await _read(database, 'depot')).usageType, 'portfolio');
      expect(
        await database.accountCanBeUsed('u', 'depot', 'portfolio'),
        isTrue,
      );
      await database.deleteLinkedLedgerEntries('t', 'u');
      expect(await _balance(database, 'giro'), 1000);
      expect(await _balance(database, 'depot'), 500);
    });

    test('eine normale Buchung bleibt dort ausgeschlossen', () async {
      await _depot(database);
      await expectLater(
        database.saveLedgerEntry(_entry('x', 'depot', 10)),
        throwsStateError,
      );
    });
  });

  test('Serie löschen entfernt auch die Fahrzeugkosten', () async {
    await _account(database, 'giro', 'household');
    await database.saveVehicle(
      VehiclesCompanion.insert(
        id: 'auto',
        userId: 'u',
        vehicleType: 'Auto',
        make: 'VW',
        model: 'Golf',
        year: 2020,
        createdAt: _now,
        updatedAt: _now,
      ),
    );
    await database.saveLedgerEntries([
      _entry('v1', 'giro', 40, series: 's', vehicle: 'auto'),
      _entry('v2', 'giro', 40, series: 's', vehicle: 'auto'),
    ]);
    Future<int> costs() async => (await (database.select(
      database.vehicleCosts,
    )..where((row) => row.deletedAt.isNull())).get()).length;
    expect(await costs(), 2);
    await database.deleteLedgerSeries('s', 'u');
    expect(await costs(), 0);
  });

  test('Umhängen von einem gelöschten Konto belastet das neue', () async {
    await _account(database, 'alt', 'household');
    await _account(database, 'neu', 'household');
    await database.saveLedgerEntry(_entry('b', 'alt', 100));
    await database.deleteAccount('alt', 'u');
    await database.saveLedgerEntry(_entry('b', 'neu', 100));
    expect(await _balance(database, 'neu'), 900);
  });

  test('Abgleich führt Käufe und Dividende beider Geräte zusammen', () async {
    await _depot(database);
    final other = await _open();
    addTearDown(other.close);
    await other.mergeUserData('u', await database.exportUserData('u'));

    await _buy(database, 'kauf-a', 1, _daysAgo(9));
    await database.receiveDividend(
      userId: 'u',
      investment: await _position(database),
      accountId: 'depot',
      dueDate: _daysAgo(8),
      amount: 50,
    );
    await _buy(other, 'kauf-b', 2, _daysAgo(7));

    await other.mergeUserData('u', await database.exportUserData('u'));
    await database.mergeUserData('u', await other.exportUserData('u'));
    for (final device in [database, other]) {
      expect((await _position(device)).quantity, 13);
      // 1000 - 13 * 50 + 50
      expect(await _balance(device, 'depot'), closeTo(400, 1e-6));
    }
  });

  test('Abgleich lässt von Hand geänderte Stückzahl stehen', () async {
    await _depot(database);
    await (database.update(
      database.investments,
    )).write(const InvestmentsCompanion(quantity: Value(99)));
    final other = await _open();
    addTearDown(other.close);
    await other.mergeUserData('u', await database.exportUserData('u'));
    expect((await _position(other)).quantity, 99);
  });

  group('Verkauf stornieren', () {
    Future<void> sell(double quantity) => database.sellInvestment(
      userId: 'u',
      investmentId: 'aktie',
      quantity: quantity,
      pricePerUnit: 60,
      fees: 0,
      soldAt: _daysAgo(20),
    );
    Future<String> saleId() async =>
        (await database.select(database.portfolioSales).getSingle()).id;

    for (final quantity in [4.0, 10.0]) {
      test('$quantity von 10 Stück', () async {
        await _depot(database);
        await sell(quantity);
        await database.cancelSale(await saleId(), 'u');
        final position = await _position(database);
        expect(position.quantity, 10);
        expect(position.deletedAt, isNull);
        expect(await _balance(database, 'depot'), closeTo(500, 1e-6));
        expect(await database.watchPortfolioSales('u').first, isEmpty);
      });
    }

    test('einer Position im Papierkorb wird abgelehnt', () async {
      await _depot(database);
      await sell(4);
      await database.deleteInvestment('aktie', 'u');
      await expectLater(
        database.cancelSale(await saleId(), 'u'),
        throwsStateError,
      );
    });

    test('kommt beim Abgleich auf dem anderen Gerät an', () async {
      await _depot(database);
      await sell(4);
      final other = await _open();
      addTearDown(other.close);
      await other.mergeUserData('u', await database.exportUserData('u'));
      await database.cancelSale(await saleId(), 'u');
      await _buy(other, 'neu', 1, _daysAgo(3));
      await other.mergeUserData('u', await database.exportUserData('u'));
      await database.mergeUserData('u', await other.exportUserData('u'));
      for (final device in [database, other]) {
        expect((await _position(device)).quantity, 11);
        expect(await _balance(device, 'depot'), closeTo(450, 1e-6));
      }
    });

    test('eines Sachwerts gibt Gramm und Einkaufswert zurück', () async {
      await _account(database, 'depot', 'portfolio');
      await database.savePhysicalAsset(
        PhysicalAssetsCompanion.insert(
          id: 'gold',
          userId: 'u',
          accountId: const Value('depot'),
          name: 'Gold',
          weightGrams: const Value(10),
          purchasePrice: const Value(500),
          purchaseDate: Value(_daysAgo(50)),
          currentPricePerGram: const Value(60),
          createdAt: _now,
          updatedAt: _now,
        ),
      );
      await database.sellPhysicalAsset(
        userId: 'u',
        assetId: 'gold',
        grams: 10,
        pricePerGram: 60,
        fees: 0,
        soldAt: _daysAgo(2),
        destinationAccountId: 'depot',
      );
      expect(await _balance(database, 'depot'), 1600);
      await database.cancelSale(await saleId(), 'u');
      final gold = await database.select(database.physicalAssets).getSingle();
      expect(
        (gold.weightGrams, gold.purchasePrice, gold.currentValue),
        (10, 500, 600),
      );
      expect(gold.deletedAt, isNull);
      expect(await _balance(database, 'depot'), 1000);
    });
  });

  group('Serie ab einer Buchung', () {
    LedgerEntriesCompanion part(int daysAgo) => _entry(
      'm$daysAgo',
      'giro',
      100,
      series: 's',
    ).copyWith(bookingDate: Value(_daysAgo(daysAgo)));
    setUp(() async {
      await _account(database, 'giro', 'household');
      await database.saveLedgerEntries([part(60), part(30), part(1)]);
    });

    test('ändern lässt frühere stehen', () async {
      final edited = await (database.select(
        database.ledgerEntries,
      )..where((row) => row.id.equals('m30'))).getSingle();
      await database.updateLedgerSeries(
        's',
        'u',
        part(30).copyWith(amount: const Value(150)),
        edited: edited,
        from: edited.bookingDate,
      );
      final rows = await database.select(database.ledgerEntries).get();
      expect(
        {for (final row in rows) row.id: row.amount},
        {'m60': 100, 'm30': 150, 'm1': 150},
      );
      expect(await _balance(database, 'giro'), 600);
    });

    test('löschen lässt frühere stehen', () async {
      await database.deleteLedgerSeries('s', 'u', from: _daysAgo(30));
      final rows = await (database.select(
        database.ledgerEntries,
      )..where((row) => row.deletedAt.isNull())).get();
      expect(rows.map((row) => row.id), ['m60']);
      expect(await _balance(database, 'giro'), 900);
    });
  });

  group('Kontoabgleich', () {
    setUp(() async {
      await _account(database, 'giro', 'household');
      await database.saveLedgerEntry(
        _entry('heute', 'giro', 50).copyWith(bookingDate: Value(_today)),
      );
    });

    test('übernimmt den Stand der Bank trotz heutiger Buchung', () async {
      await database.reconcileAccount(
        userId: 'u',
        accountId: 'giro',
        actual: 900,
      );
      expect(await _balance(database, 'giro'), closeTo(900, 1e-6));
      expect((await _read(database, 'giro')).availableBalance, 900);
    });

    test('bucht die Differenz auf Wunsch', () async {
      await database.reconcileAccount(
        userId: 'u',
        accountId: 'giro',
        actual: 920.5,
        asBooking: true,
      );
      expect(await _balance(database, 'giro'), closeTo(920.5, 1e-6));
      final booking = await (database.select(
        database.ledgerEntries,
      )..where((row) => row.merchant.equals('Kontoabgleich'))).getSingle();
      expect((booking.amount, booking.isIncome), (29.5, false));
    });
  });
}
