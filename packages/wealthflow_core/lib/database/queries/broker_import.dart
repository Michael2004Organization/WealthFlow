part of '../app_database.dart';

/// What a broker import changed.
class BrokerImportSummary {
  int buys = 0;
  int sells = 0;
  int dividends = 0;
  int createdPositions = 0;
  int duplicates = 0;

  /// Dividends left out because the depot's cash is not booked.
  int skipped = 0;
  final failures = <String>[];

  /// What happened to each row, oldest first.
  final rows = <BrokerImportRow>[];

  int get imported => buys + sells + dividends;
}

enum BrokerRowStatus { imported, duplicate, skipped, failed }

typedef BrokerImportRow = ({
  BrokerTransaction transaction,
  BrokerRowStatus status,
  String message,
});

/// Imports buys, sells and dividends of a broker export into one depot.
extension BrokerImportQueries on AppDatabase {
  /// Rows are applied oldest first. Positions are matched by ISIN within
  /// [accountId]; unknown ones are created. Running the same file twice
  /// changes nothing: rows keep the broker's id. Sales and dividends entered
  /// by hand or by an older version are recognised by day and amount.
  ///
  /// With [bookCash], buys take their price from the depot's cash and
  /// dividends are paid into it (sells always credit it).
  Future<BrokerImportSummary> importBrokerTransactions({
    required String userId,
    required String accountId,
    required List<BrokerTransaction> transactions,
    bool bookCash = true,
  }) async {
    final summary = BrokerImportSummary();
    final ordered = [...transactions.indexed]
      ..sort((a, b) {
        final byDate = a.$2.date.compareTo(b.$2.date);
        if (byDate != 0) return byDate;
        // Bought before sold on the same day.
        final byKind = a.$2.kind.index.compareTo(b.$2.kind.index);
        return byKind != 0 ? byKind : a.$1.compareTo(b.$1);
      });
    final claimed = <String>{};
    for (final (_, row) in ordered) {
      var status = BrokerRowStatus.imported;
      var message = '';
      try {
        final outcome = await _importBrokerRow(
          userId: userId,
          accountId: accountId,
          row: row,
          bookCash: bookCash,
          transactions: transactions,
          claimed: claimed,
        );
        switch (outcome) {
          case _BrokerOutcome.duplicate:
            summary.duplicates++;
            status = BrokerRowStatus.duplicate;
          case _BrokerOutcome.skipped:
            summary.skipped++;
            status = BrokerRowStatus.skipped;
          case _BrokerOutcome.createdAndBought:
            summary.createdPositions++;
            summary.buys++;
          case _BrokerOutcome.bought:
            summary.buys++;
          case _BrokerOutcome.sold:
            summary.sells++;
          case _BrokerOutcome.dividend:
            summary.dividends++;
        }
      } catch (error) {
        status = BrokerRowStatus.failed;
        message = _message(error);
        summary.failures.add('${row.name} (${_day(row.date)}): $message');
      }
      summary.rows.add((transaction: row, status: status, message: message));
    }
    return summary;
  }

  /// What [importBrokerTransactions] would do, without changing anything:
  /// the import runs in a transaction that is taken back.
  Future<BrokerImportSummary> previewBrokerTransactions({
    required String userId,
    required String accountId,
    required List<BrokerTransaction> transactions,
    bool bookCash = true,
  }) async {
    late BrokerImportSummary summary;
    try {
      await transaction(() async {
        summary = await importBrokerTransactions(
          userId: userId,
          accountId: accountId,
          transactions: transactions,
          bookCash: bookCash,
        );
        throw const _PreviewDone();
      });
    } on _PreviewDone {
      return summary;
    }
  }

  /// [claimed] holds the earlier sales and dividends already matched to a
  /// row of this file, so that each stands for one row only.
  Future<_BrokerOutcome> _importBrokerRow({
    required String userId,
    required String accountId,
    required BrokerTransaction row,
    required bool bookCash,
    required List<BrokerTransaction> transactions,
    required Set<String> claimed,
  }) async {
    final positions = await _positionsByIsin(userId, accountId, row.isin);
    final live = positions.where((item) => item.deletedAt == null).firstOrNull;
    final positionIds = positions.map((item) => item.id).toList();
    final importId = 'broker-${_stableId(row.id)}';
    switch (row.kind) {
      case BrokerTransactionKind.buy:
        final existing = await (select(
          investmentPurchases,
        )..where((r) => r.id.equals(importId))).getSingleOrNull();
        if (existing != null) return _BrokerOutcome.duplicate;
        var investment = live;
        var created = false;
        if (investment == null) {
          investment = await _createBrokerPosition(userId, accountId, row);
          created = true;
        }
        _requireEuro(investment);
        await recordInvestmentPurchase(
          userId: userId,
          investmentId: investment.id,
          purchaseDate: row.date,
          purchasePrice: row.price,
          quantity: row.shares,
          fees: row.fee,
          buy: bookCash,
          id: importId,
        );
        return created
            ? _BrokerOutcome.createdAndBought
            : _BrokerOutcome.bought;
      case BrokerTransactionKind.sell:
        final sales =
            await (select(portfolioSales)..where(
                  (r) =>
                      r.userId.equals(userId) &
                      (r.id.equals(importId) |
                          r.investmentId.isIn(positionIds)),
                ))
                .get();
        if (sales.any((sale) => sale.id == importId)) {
          return _BrokerOutcome.duplicate;
        }
        final known = sales
            .where(
              (sale) =>
                  sale.deletedAt == null &&
                  !sale.id.startsWith('broker-') &&
                  !claimed.contains(sale.id) &&
                  _sameDay(sale.soldAt, row.date) &&
                  (sale.quantity - row.shares).abs() < 1e-6,
            )
            .firstOrNull;
        if (known != null) {
          claimed.add(known.id);
          return _BrokerOutcome.duplicate;
        }
        if (live == null) {
          throw StateError(
            positions.isEmpty
                ? 'Keine Position mit ISIN ${row.isin} im Depot.'
                : 'Die Position ist bereits verkauft oder gelöscht.',
          );
        }
        _requireEuro(live);
        await sellInvestment(
          userId: userId,
          investmentId: live.id,
          quantity: row.shares,
          pricePerUnit: row.price,
          fees: row.fee,
          soldAt: row.date,
          id: importId,
        );
        return _BrokerOutcome.sold;
      case BrokerTransactionKind.dividend:
        final amount = double.parse(row.netAmount.toStringAsFixed(2));
        final receipts =
            await (select(dividendReceipts)..where(
                  (r) =>
                      r.userId.equals(userId) &
                      r.status.equals('received') &
                      r.deletedAt.isNull() &
                      (r.id.equals(importId) |
                          r.investmentId.isIn(positionIds)),
                ))
                .get();
        if (receipts.any((receipt) => receipt.id == importId)) {
          return _BrokerOutcome.duplicate;
        }
        final known = receipts
            .where(
              (receipt) =>
                  !receipt.id.startsWith('broker-') &&
                  !claimed.contains(receipt.id) &&
                  positionIds.any(
                    (id) => receipt.id == dividendReceiptId(id, row.date),
                  ) &&
                  // Confirmed from the forecast, day and amount may differ;
                  // then it stands for this row unless another one fits.
                  (_isReceiptOf(receipt, row) ||
                      !transactions.any(
                        (other) =>
                            other.kind == BrokerTransactionKind.dividend &&
                            other.isin == row.isin &&
                            _isReceiptOf(receipt, other),
                      )),
            )
            .firstOrNull;
        if (known != null) {
          claimed.add(known.id);
          return _BrokerOutcome.duplicate;
        }
        // Paid out after everything was sold, it belongs to the closed
        // position; a deleted one gets no more dividends.
        final investment =
            live ??
            positions.where((item) => !isDeletedHolding(item)).lastOrNull;
        if (investment == null) {
          throw StateError(
            positions.isEmpty
                ? 'Keine Position mit ISIN ${row.isin} im Depot.'
                : 'Die Position wurde gelöscht.',
          );
        }
        if (!bookCash) return _BrokerOutcome.skipped;
        final monthId = dividendReceiptId(investment.id, row.date);
        final monthTaken = receipts.any((receipt) => receipt.id == monthId);
        await receiveDividend(
          userId: userId,
          investment: investment,
          accountId: accountId,
          dueDate: row.date,
          paymentDate: row.date,
          amount: amount,
          receiptId: monthTaken ? importId : null,
        );
        if (!monthTaken) claimed.add(monthId);
        return _BrokerOutcome.dividend;
    }
  }

  bool _isReceiptOf(DividendReceipt receipt, BrokerTransaction row) =>
      _sameDay(receipt.paymentDate, row.date) &&
      (receipt.amount - row.netAmount).abs() < .011;

  /// All positions with [isin] in the depot, also sold and deleted ones.
  Future<List<Investment>> _positionsByIsin(
    String userId,
    String accountId,
    String isin,
  ) async {
    final rows =
        await (select(investments)
              ..where(
                (r) => r.userId.equals(userId) & r.accountId.equals(accountId),
              )
              ..orderBy([(r) => OrderingTerm.asc(r.createdAt)]))
            .get();
    return rows
        .where((item) => item.isin.trim().toUpperCase() == isin)
        .toList();
  }

  Future<Investment> _createBrokerPosition(
    String userId,
    String accountId,
    BrokerTransaction row,
  ) async {
    final now = DateTime.now().toUtc();
    final id = AppDatabase._uuid.v4();
    await saveInvestment(
      InvestmentsCompanion.insert(
        id: id,
        userId: userId,
        accountId: Value(accountId),
        name: row.name,
        isin: Value(row.isin),
        assetType: row.assetType,
        instrumentCurrency: const Value('EUR'),
        dividendCurrency: const Value('EUR'),
        broker: const Value('Trade Republic'),
        purchaseDate: row.date,
        purchasePrice: row.price,
        // Filled in from the purchases that follow.
        quantity: 0,
        currentPrice: row.price,
        createdAt: now,
        updatedAt: now,
      ),
    );
    return (select(investments)..where((r) => r.id.equals(id))).getSingle();
  }

  /// Trade Republic books in EUR; a position kept in another currency would
  /// mix up prices.
  void _requireEuro(Investment investment) {
    final currency = investment.instrumentCurrency.toUpperCase();
    if (currency.isNotEmpty && currency != 'EUR') {
      throw StateError(
        'Die Position wird in $currency geführt, der Export in EUR.',
      );
    }
  }
}

enum _BrokerOutcome {
  duplicate,
  skipped,
  createdAndBought,
  bought,
  sold,
  dividend,
}

/// Takes the transaction of a preview back.
class _PreviewDone implements Exception {
  const _PreviewDone();
}

/// The broker id as a plain text key (works the same on web).
String _stableId(String value) =>
    value.replaceAll(RegExp(r'[^A-Za-z0-9.-]'), '_');

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _day(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}.'
    '${date.month.toString().padLeft(2, '0')}.${date.year}';

String _message(Object error) => switch (error) {
  StateError(:final message) => message,
  ArgumentError(:final message) => '$message',
  _ => '$error',
};
