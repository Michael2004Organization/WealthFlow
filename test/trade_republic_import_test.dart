import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/trade_republic_csv.dart';

const _userId = 'owner';

// Layout as described for the Trade Republic export (comma variant).
const _header =
    '"datetime","date","account_type","category","type","asset_class",'
    '"name","symbol","shares","price","amount","fee","tax","currency",'
    '"original_amount","original_currency","fx_rate","description",'
    '"transaction_id","counterparty_name","counterparty_iban",'
    '"payment_reference","mcc_code"';

String _row(
  String date,
  String type,
  String assetClass,
  String name,
  String isin,
  String shares,
  String price,
  String amount,
  String fee,
  String tax,
  String id, {
  String account = 'DEFAULT',
}) =>
    '"${date}T09:00:00.000Z","$date","$account","TRADING","$type",'
    '"$assetClass","$name","$isin","$shares","$price","$amount","$fee",'
    '"$tax","EUR","","","","","$id","","","",""';

final _csv = [
  _header,
  _row(
    '2026-01-02',
    'CUSTOMER_INBOUND',
    '',
    '',
    '',
    '',
    '',
    '1000.00',
    '',
    '',
    'in-1',
  ),
  _row(
    '2026-01-05',
    'BUY',
    'STOCK',
    'Apple',
    'US0378331005',
    '2.0000000000',
    '180.500000',
    '-361.00',
    '-1.00',
    '',
    'buy-1',
  ),
  _row(
    '2026-02-01',
    'SAVINGS_PLAN_EXECUTED',
    'FUND',
    'Core MSCI World USD (Acc)',
    'IE00B4L5Y983',
    '1.2345000000',
    '101.230000',
    '-124.97',
    '',
    '',
    'plan-1',
  ),
  _row(
    '2026-03-10',
    'DIVIDEND',
    'STOCK',
    'Apple',
    'US0378331005',
    '2.0000000000',
    '',
    '0.52',
    '',
    '-0.08',
    'div-1',
  ),
  _row(
    '2026-07-15',
    'SELL',
    'STOCK',
    'Apple',
    'US0378331005',
    '-1.0000000000',
    '210.000000',
    '210.00',
    '-1.00',
    '-7.65',
    'sell-1',
  ),
  _row(
    '2026-08-01',
    'BUY',
    'STOCK',
    'Kinderaktie',
    'DE0001',
    '1',
    '10',
    '-10.00',
    '',
    '',
    'junior-1',
    account: 'JUNIOR',
  ),
].join('\n');

void main() {
  group('parser', () {
    test('reads buys, savings plans, dividends and sells', () {
      final result = parseTradeRepublicCsv(_csv);
      expect(result.error, isNull);
      expect(result.transactions.map((row) => row.kind), [
        BrokerTransactionKind.buy,
        BrokerTransactionKind.buy,
        BrokerTransactionKind.dividend,
        BrokerTransactionKind.sell,
      ]);
      final buy = result.transactions.first;
      expect(buy.isin, 'US0378331005');
      expect(buy.shares, 2);
      expect(buy.price, 180.5);
      expect(buy.fee, 1);
      expect(result.transactions[1].assetType, 'ETF');
      final dividend = result.transactions[2];
      expect(dividend.netAmount, closeTo(.44, 1e-9));
      final sell = result.transactions[3];
      expect(sell.shares, 1);
      expect(sell.tax, 7.65);
      expect(result.skippedTypes, {'CUSTOMER_INBOUND': 1, 'Junior-Depot': 1});
    });

    test('semicolon variant and German numbers', () {
      final result = parseTradeRepublicCsv(
        'date;type;name;symbol;shares;price;amount;fee;tax\n'
        '05.01.2026;Kauf;Apple;US0378331005;2;180,50;-361,00;-1,00;0\n',
      );
      expect(result.transactions.single.price, 180.5);
      expect(result.transactions.single.date, DateTime(2026, 1, 5));
    });

    test('rejects other files', () {
      expect(
        parseTradeRepublicCsv('Buchungstag;Betrag\n1.1.2026;5').error,
        isNotNull,
      );
    });
  });

  group('import', () {
    late AppDatabase database;

    setUp(() async {
      database = AppDatabase.forTesting(NativeDatabase.memory());
      final now = DateTime.utc(2026, 1, 1);
      await database.createUser(
        UsersCompanion.insert(
          id: _userId,
          email: 'owner@example.test',
          displayName: 'Owner',
          passwordHash: 'hash',
          passwordSalt: 'salt',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await database.savePreferences(
        UserPreferencesCompanion.insert(userId: _userId, updatedAt: now),
      );
      await database.saveAccount(
        AccountsCompanion.insert(
          id: 'tr',
          userId: _userId,
          bankName: 'Trade Republic',
          label: 'Depot',
          balance: const Value(1000),
          usageType: const Value('portfolio'),
          createdAt: now,
          updatedAt: now,
        ),
      );
    });

    tearDown(() => database.close());

    test('books positions, sale and dividend once', () async {
      final rows = parseTradeRepublicCsv(_csv).transactions;
      final first = await database.importBrokerTransactions(
        userId: _userId,
        accountId: 'tr',
        transactions: rows,
      );
      expect(first.failures, isEmpty);
      expect(first.buys, 2);
      expect(first.createdPositions, 2);
      expect(first.sells, 1);
      expect(first.dividends, 1);

      final positions = await database.select(database.investments).get();
      final apple = positions.firstWhere((item) => item.isin == 'US0378331005');
      expect(apple.quantity, 1);
      expect(apple.assetType, 'Aktie');
      expect(
        positions.firstWhere((item) => item.isin == 'IE00B4L5Y983').assetType,
        'ETF',
      );

      final again = await database.importBrokerTransactions(
        userId: _userId,
        accountId: 'tr',
        transactions: rows,
      );
      expect(again.imported, 0);
      expect(again.duplicates, 4);
      final after = await database.select(database.investments).get();
      expect(
        after.firstWhere((item) => item.isin == 'US0378331005').quantity,
        1,
      );
    });

    test('a sale without position is reported, not guessed', () async {
      final sell = parseTradeRepublicCsv(_csv).transactions.last;
      final summary = await database.importBrokerTransactions(
        userId: _userId,
        accountId: 'tr',
        transactions: [sell],
      );
      expect(summary.imported, 0);
      expect(summary.failures.single, contains('US0378331005'));
    });

    BrokerTransaction row(
      BrokerTransactionKind kind,
      String id,
      DateTime date, {
      double shares = 1,
      double amount = 10,
    }) => BrokerTransaction(
      kind: kind,
      id: id,
      date: date,
      isin: 'US1',
      name: 'Aktie',
      assetType: 'Aktie',
      shares: shares,
      price: 10,
      amount: amount,
      fee: 0,
      tax: 0,
    );
    Future<BrokerImportSummary> run(List<BrokerTransaction> rows) =>
        database.importBrokerTransactions(
          userId: _userId,
          accountId: 'tr',
          transactions: rows,
        );
    const buy = BrokerTransactionKind.buy;
    const sell = BrokerTransactionKind.sell;
    const dividend = BrokerTransactionKind.dividend;

    test('gleiche Verkäufe und zwei Dividenden im Monat zählen', () async {
      final rows = [
        row(buy, 'k', DateTime(2026, 1, 5), shares: 5),
        row(sell, 'v1', DateTime(2026, 3, 2)),
        row(sell, 'v2', DateTime(2026, 3, 2)),
        row(dividend, 'd1', DateTime(2026, 4, 2), amount: 3),
        row(dividend, 'd2', DateTime(2026, 4, 20), amount: 4),
      ];
      final first = await run(rows);
      expect((first.sells, first.dividends), (2, 2));
      final again = await run(rows.reversed.toList());
      expect((again.imported, again.duplicates), (0, 5));
      expect(again.failures, isEmpty);
    });

    test('nach Komplettverkauf: Dividende und erneuter Import', () async {
      final rows = [
        row(buy, 'k', DateTime(2026, 1, 5)),
        row(sell, 'v', DateTime(2026, 3, 2)),
        row(dividend, 'd', DateTime(2026, 3, 20)),
      ];
      final first = await run(rows);
      expect(first.failures, isEmpty);
      expect(first.imported, 3);
      final again = await run(rows);
      expect((again.imported, again.duplicates), (0, 3));
      expect(again.failures, isEmpty);
    });

    test('von Hand erfasster Verkauf steht nur für eine Zeile', () async {
      await run([row(buy, 'k', DateTime(2026, 1, 5), shares: 5)]);
      final position = await database.select(database.investments).getSingle();
      await database.sellInvestment(
        userId: _userId,
        investmentId: position.id,
        quantity: 1,
        pricePerUnit: 10,
        fees: 0,
        soldAt: DateTime(2026, 3, 2, 14),
      );
      final sales = [
        row(sell, 'v1', DateTime(2026, 3, 2)),
        row(sell, 'v2', DateTime(2026, 3, 2)),
      ];
      final summary = await run(sales);
      expect((summary.sells, summary.duplicates), (1, 1));
      expect((await run(sales)).duplicates, 2);
    });

    test('aus der Vorschau bestätigte Dividende wird erkannt', () async {
      await run([row(buy, 'k', DateTime(2026, 1, 5), shares: 5)]);
      final position = await database.select(database.investments).getSingle();
      await database.receiveDividend(
        userId: _userId,
        investment: position,
        accountId: 'tr',
        dueDate: DateTime(2026, 4, 15),
        amount: 3.8,
      );
      final summary = await run([
        row(dividend, 'd', DateTime(2026, 4, 20), amount: 4),
      ]);
      expect((summary.dividends, summary.duplicates), (0, 1));
    });

    test('die Vorschau zeigt jede Zeile und ändert nichts', () async {
      await run([row(buy, 'k', DateTime(2026, 1, 5))]);
      final before = await database.select(database.accounts).getSingle();
      final summary = await database.previewBrokerTransactions(
        userId: _userId,
        accountId: 'tr',
        transactions: [
          row(buy, 'k', DateTime(2026, 1, 5)),
          row(buy, 'k2', DateTime(2026, 1, 6)),
          row(sell, 'v', DateTime(2026, 2, 6), shares: 9),
          row(sell, 'v2', DateTime(2026, 2, 7), shares: 2),
        ],
      );
      expect(summary.rows.map((row) => row.status), [
        BrokerRowStatus.duplicate,
        BrokerRowStatus.imported,
        BrokerRowStatus.failed,
        BrokerRowStatus.imported,
      ]);
      expect(await database.select(database.portfolioSales).get(), isEmpty);
      expect(
        await database.select(database.investmentPurchases).get(),
        hasLength(1),
      );
      final after = await database.select(database.accounts).getSingle();
      expect(after.balance, before.balance);
    });
  });
}
