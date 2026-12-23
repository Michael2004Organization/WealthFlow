part of '../app_database.dart';

/// Konten, Kontostände und Kontonutzung.
extension AccountQueries on AppDatabase {
  /// Books entries whose date has arrived since the app was opened.
  Future<void> applyDueLedgerEntries(String userId) async {
    await applyStandingOrders(userId);
    final due = await _applyDueLedgerEntries(userId);
    if (await _refreshBalances(userId) || due) await captureNetWorth(userId);
  }

  Stream<List<Account>> watchAccounts(String userId) async* {
    await applyStandingOrders(userId);
    final due = await _applyDueLedgerEntries(userId);
    if (await _refreshBalances(userId) || due) await captureNetWorth(userId);
    yield* (select(accounts)
          ..where((row) => row.userId.equals(userId) & row.deletedAt.isNull())
          ..orderBy([
            (row) => OrderingTerm.asc(row.displayOrder),
            (row) => OrderingTerm.asc(row.label),
          ]))
        .watch();
  }

  Stream<List<AccountBalanceHistory>> watchAccountBalanceHistories(
    String userId,
  ) =>
      (select(accountBalanceHistories)
            ..where((row) => row.userId.equals(userId) & row.deletedAt.isNull())
            ..orderBy([(row) => OrderingTerm.asc(row.effectiveAt)]))
          .watch();

  Future<void> saveAccount(
    AccountsCompanion value, {
    DateTime? balanceEffectiveAt,
  }) async {
    final old = await (select(
      accounts,
    )..where((row) => row.id.equals(value.id.value))).getSingleOrNull();
    if (old != null && value.usageType.present) {
      final requested = value.usageType.value;
      if (old.usageType != 'unassigned' && requested != old.usageType) {
        throw StateError(
          'Die Verwendung eines bereits zugeordneten Kontos kann nicht geändert werden.',
        );
      }
      if (requested != 'unassigned' &&
          !await accountCanBeUsed(old.userId, old.id, requested)) {
        throw StateError('Das Konto enthält Daten aus einem anderen Modul.');
      }
    }
    var valueToSave = value;
    if (old == null && !value.displayOrder.present) {
      final siblings =
          await (select(accounts)..where(
                (row) =>
                    row.userId.equals(value.userId.value) &
                    row.deletedAt.isNull(),
              ))
              .get();
      final nextOrder =
          siblings.fold<int>(
            0,
            (maximum, account) =>
                account.displayOrder > maximum ? account.displayOrder : maximum,
          ) +
          1;
      valueToSave = value.copyWith(displayOrder: Value(nextOrder));
    }
    // Read first: a balance recorded for a past day must not replace a newer
    // one.
    final superseded =
        old != null &&
        balanceEffectiveAt != null &&
        await _hasNewerBalance(old.id, balanceEffectiveAt);
    await transaction(() async {
      await into(accounts).insertOnConflictUpdate(valueToSave);
      if (balanceEffectiveAt != null) {
        final saved = await (select(
          accounts,
        )..where((row) => row.id.equals(value.id.value))).getSingle();
        await into(accountBalanceHistories).insert(
          AccountBalanceHistoriesCompanion.insert(
            id: AppDatabase._uuid.v4(),
            userId: saved.userId,
            accountId: saved.id,
            effectiveAt: balanceEffectiveAt,
            balance: saved.balance,
            availableBalance: saved.availableBalance,
            createdAt: DateTime.now().toUtc(),
          ),
        );
        if (superseded) {
          await (update(accounts)..where((row) => row.id.equals(old.id))).write(
            AccountsCompanion(
              balance: Value(old.balance),
              availableBalance: Value(old.availableBalance),
            ),
          );
        }
        await _refreshBalances(saved.userId, accountId: saved.id);
      }
    });
    await captureNetWorth(value.userId.value);
  }

  Future<void> saveAccountBalanceHistory({
    required String userId,
    required String accountId,
    required DateTime effectiveAt,
    required double balance,
    required double availableBalance,
  }) async {
    final account =
        await (select(accounts)..where(
              (row) =>
                  row.id.equals(accountId) &
                  row.userId.equals(userId) &
                  row.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    if (account == null) throw StateError('Das Konto wurde nicht gefunden.');
    final superseded = await _hasNewerBalance(accountId, effectiveAt);
    await transaction(() async {
      await into(accountBalanceHistories).insert(
        AccountBalanceHistoriesCompanion.insert(
          id: AppDatabase._uuid.v4(),
          userId: userId,
          accountId: accountId,
          effectiveAt: effectiveAt,
          balance: balance,
          availableBalance: availableBalance,
          createdAt: DateTime.now().toUtc(),
        ),
      );
      if (!superseded && !effectiveAt.isAfter(DateTime.now())) {
        await (update(
          accounts,
        )..where((row) => row.id.equals(accountId))).write(
          AccountsCompanion(
            balance: Value(balance),
            availableBalance: Value(availableBalance),
            updatedAt: Value(DateTime.now().toUtc()),
          ),
        );
      }
      await _refreshBalances(userId, accountId: accountId);
    });
    await captureNetWorth(userId);
  }

  /// Sets the balance of an account to [actual], what the bank shows now.
  /// With [asBooking] the difference becomes a booking of today; otherwise
  /// only the balance is recorded.
  Future<void> reconcileAccount({
    required String userId,
    required String accountId,
    required double actual,
    bool asBooking = false,
  }) async {
    Future<Account?> read() =>
        (select(accounts)..where(
              (row) =>
                  row.id.equals(accountId) &
                  row.userId.equals(userId) &
                  row.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    await transaction(() async {
      await _refreshBalances(userId, accountId: accountId);
      final account = await read();
      if (account == null) {
        throw StateError('Das Konto wurde nicht gefunden.');
      }
      final difference = actual - account.balance;
      if (difference.abs() < .005) return;
      final now = DateTime.now();
      if (asBooking) {
        await saveLedgerEntry(
          LedgerEntriesCompanion.insert(
            id: AppDatabase._uuid.v4(),
            userId: userId,
            bookingDate: DateTime(now.year, now.month, now.day),
            amount: roundCents(difference.abs()),
            isIncome: Value(difference > 0),
            category: 'Sonstiges',
            merchant: const Value('Kontoabgleich'),
            description: const Value('Differenz zum Kontostand der Bank'),
            accountId: Value(accountId),
            createdAt: now.toUtc(),
            updatedAt: now.toUtc(),
          ),
        );
        return;
      }
      // A recorded balance is the opening balance of its day; the bookings
      // of today come on top. So it is recorded without them.
      Future<void> record(double balance) => saveAccountBalanceHistory(
        userId: userId,
        accountId: accountId,
        effectiveAt: now,
        balance: balance,
        availableBalance: account.availableBalance + difference,
      );
      await record(actual);
      final today = (await read())!.balance - actual;
      if (today.abs() >= .005) {
        await (delete(accountBalanceHistories)..where(
              (row) =>
                  row.accountId.equals(accountId) & row.effectiveAt.equals(now),
            ))
            .go();
        await record(actual - today);
      }
      await (update(accounts)..where((row) => row.id.equals(accountId))).write(
        AccountsCompanion(
          availableBalance: Value(account.availableBalance + difference),
        ),
      );
    });
    await captureNetWorth(userId);
  }

  /// Whether a balance valid after [effectiveAt] and until today exists.
  Future<bool> _hasNewerBalance(String accountId, DateTime effectiveAt) async =>
      (await (select(accountBalanceHistories)
                ..limit(1)
                ..where(
                  (row) =>
                      row.accountId.equals(accountId) &
                      row.deletedAt.isNull() &
                      row.effectiveAt.isBiggerThanValue(effectiveAt) &
                      row.effectiveAt.isSmallerOrEqualValue(DateTime.now()),
                ))
              .get())
          .isNotEmpty;

  /// Brings the stored balances in line with [accountBalanceAt], the balance
  /// shown everywhere. Accounts without a recorded balance keep the stored
  /// one, there is nothing to derive it from. With [depotsOnly] household
  /// accounts are left out, whose bookings keep the stored balance up to
  /// date themselves. Returns whether a balance changed.
  Future<bool> _refreshBalances(
    String userId, {
    String? accountId,
    bool depotsOnly = false,
  }) async {
    final rows =
        await (select(accounts)..where(
              (row) =>
                  row.userId.equals(userId) &
                  row.deletedAt.isNull() &
                  (accountId == null
                      ? const Constant(true)
                      : row.id.equals(accountId)) &
                  (depotsOnly
                      ? row.usageType.equals('portfolio')
                      : const Constant(true)),
            ))
            .get();
    if (rows.isEmpty) return false;
    final ids = rows.map((row) => row.id).toList();
    final now = DateTime.now();
    final histories =
        await (select(accountBalanceHistories)..where(
              (row) =>
                  row.accountId.isIn(ids) &
                  row.deletedAt.isNull() &
                  row.effectiveAt.isSmallerOrEqualValue(now),
            ))
            .get();
    if (histories.isEmpty) return false;
    final recorded = histories.map((row) => row.accountId).toSet();
    final entries =
        await (select(ledgerEntries)..where(
              (row) => row.accountId.isIn(recorded) & row.deletedAt.isNull(),
            ))
            .get();
    final positions = await (select(
      investments,
    )..where((row) => row.userId.equals(userId))).get();
    final purchases =
        await (select(investmentPurchases)..where(
              (row) => row.userId.equals(userId) & row.deletedAt.isNull(),
            ))
            .get();
    final sales =
        await (select(portfolioSales)..where(
              (row) => row.userId.equals(userId) & row.deletedAt.isNull(),
            ))
            .get();
    final receipts =
        await (select(dividendReceipts)..where(
              (row) => row.userId.equals(userId) & row.deletedAt.isNull(),
            ))
            .get();
    var changed = false;
    for (final account in rows) {
      if (!recorded.contains(account.id)) continue;
      final balance = accountBalanceAt(
        account: account,
        date: now,
        histories: histories,
        entries: entries,
        investments: positions,
        purchases: purchases,
        sales: sales,
        receipts: receipts,
      );
      final delta = balance - account.balance;
      if (delta.abs() < 0.000001) continue;
      changed = true;
      // Derived, not edited: updatedAt stays, so on sync a real change made
      // on another device still wins.
      await (update(accounts)..where((row) => row.id.equals(account.id))).write(
        AccountsCompanion(
          balance: Value(balance),
          availableBalance: Value(account.availableBalance + delta),
        ),
      );
    }
    return changed;
  }

  Future<void> deleteAccountBalanceHistory(String id, String userId) async {
    await (update(
      accountBalanceHistories,
    )..where((row) => row.id.equals(id) & row.userId.equals(userId))).write(
      AccountBalanceHistoriesCompanion(
        deletedAt: Value(DateTime.now().toUtc()),
      ),
    );
    await _refreshBalances(userId);
    await captureNetWorth(userId);
  }

  /// Brings back a row removed with [deleteAccountBalanceHistory] (undo).
  Future<void> restoreAccountBalanceHistory(String id, String userId) async {
    await (update(accountBalanceHistories)
          ..where((row) => row.id.equals(id) & row.userId.equals(userId)))
        .write(const AccountBalanceHistoriesCompanion(deletedAt: Value(null)));
    await _refreshBalances(userId);
    await captureNetWorth(userId);
  }

  Future<void> reorderAccounts(String userId, List<String> accountIds) async {
    await transaction(() async {
      for (final indexed in accountIds.indexed) {
        await (update(accounts)..where(
              (row) => row.id.equals(indexed.$2) & row.userId.equals(userId),
            ))
            .write(
              AccountsCompanion(
                displayOrder: Value(indexed.$1 + 1),
                updatedAt: Value(DateTime.now().toUtc()),
              ),
            );
      }
    });
    _schedulePersist(userId);
  }

  Future<void> selectAccountForUsage({
    required String userId,
    required String accountId,
    required String usageType,
  }) async {
    if (!const {'household', 'portfolio'}.contains(usageType)) {
      throw ArgumentError.value(usageType, 'usageType');
    }
    await transaction(() async {
      final account =
          await (select(accounts)..where(
                (row) =>
                    row.id.equals(accountId) &
                    row.userId.equals(userId) &
                    row.deletedAt.isNull(),
              ))
              .getSingleOrNull();
      if (account == null) throw StateError('Das Konto ist nicht verfügbar.');
      if (account.usageType != 'unassigned' && account.usageType != usageType) {
        throw StateError(
          'Das Konto wird bereits in einem anderen Modul verwendet.',
        );
      }
      final hasLedger =
          await (select(ledgerEntries)
                ..limit(1)
                ..where(
                  (row) =>
                      row.userId.equals(userId) &
                      row.accountId.equals(accountId) &
                      row.sourceType.isNotIn(const ['transfer', 'saving']) &
                      row.deletedAt.isNull(),
                ))
              .getSingleOrNull() !=
          null;
      final hasPortfolio =
          await (select(investments)
                    ..limit(1)
                    ..where(
                      (row) =>
                          row.userId.equals(userId) &
                          row.accountId.equals(accountId) &
                          row.deletedAt.isNull(),
                    ))
                  .getSingleOrNull() !=
              null ||
          await (select(physicalAssets)
                    ..limit(1)
                    ..where(
                      (row) =>
                          row.userId.equals(userId) &
                          row.accountId.equals(accountId) &
                          row.deletedAt.isNull(),
                    ))
                  .getSingleOrNull() !=
              null;
      if (usageType == 'portfolio' && hasLedger) {
        throw StateError(
          'Konten mit Haushaltsbuchungen können keinem Portfolio zugeordnet werden.',
        );
      }
      if (usageType == 'household' && hasPortfolio) {
        throw StateError(
          'Konten mit Portfolio-Daten können keinem Haushaltsbuch zugeordnet werden.',
        );
      }
      await (update(accounts)..where((row) => row.id.equals(accountId))).write(
        AccountsCompanion(
          usageType: Value(usageType),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
      if (usageType == 'portfolio') {
        await (update(investments)..where(
              (row) =>
                  row.userId.equals(userId) &
                  row.accountId.equals('') &
                  row.deletedAt.isNull(),
            ))
            .write(InvestmentsCompanion(accountId: Value(accountId)));
        await (update(physicalAssets)..where(
              (row) =>
                  row.userId.equals(userId) &
                  row.accountId.equals('') &
                  row.deletedAt.isNull(),
            ))
            .write(PhysicalAssetsCompanion(accountId: Value(accountId)));
      }
      final preference = await preferencesFor(userId);
      await into(userPreferences).insertOnConflictUpdate(
        preference
            .toCompanion(false)
            .copyWith(
              selectedHouseholdAccountId: usageType == 'household'
                  ? Value(accountId)
                  : null,
              selectedPortfolioAccountId: usageType == 'portfolio'
                  ? Value(accountId)
                  : null,
              updatedAt: Value(DateTime.now().toUtc()),
            ),
      );
    });
    _schedulePersist(userId);
  }

  Future<bool> accountCanBeUsed(
    String userId,
    String accountId,
    String usageType,
  ) async {
    final account =
        await (select(accounts)..where(
              (row) =>
                  row.id.equals(accountId) &
                  row.userId.equals(userId) &
                  row.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    if (account == null ||
        (account.usageType != 'unassigned' && account.usageType != usageType)) {
      return false;
    }
    if (usageType == 'portfolio') {
      return await (select(ledgerEntries)
                ..limit(1)
                ..where(
                  (row) =>
                      row.userId.equals(userId) &
                      row.accountId.equals(accountId) &
                      row.sourceType.isNotIn(const ['transfer', 'saving']) &
                      row.deletedAt.isNull(),
                ))
              .getSingleOrNull() ==
          null;
    }
    return await (select(investments)
                  ..limit(1)
                  ..where(
                    (row) =>
                        row.userId.equals(userId) &
                        row.accountId.equals(accountId) &
                        row.deletedAt.isNull(),
                  ))
                .getSingleOrNull() ==
            null &&
        await (select(physicalAssets)
                  ..limit(1)
                  ..where(
                    (row) =>
                        row.userId.equals(userId) &
                        row.accountId.equals(accountId) &
                        row.deletedAt.isNull(),
                  ))
                .getSingleOrNull() ==
            null;
  }

  Future<void> deleteAccount(String id, String userId) async {
    final heldPositions =
        await (select(investments)
              ..where(
                (row) =>
                    row.accountId.equals(id) &
                    row.userId.equals(userId) &
                    row.deletedAt.isNull(),
              )
              ..limit(1))
            .get();
    final heldAssets =
        await (select(physicalAssets)
              ..where(
                (row) =>
                    row.accountId.equals(id) &
                    row.userId.equals(userId) &
                    row.deletedAt.isNull(),
              )
              ..limit(1))
            .get();
    if (heldPositions.isNotEmpty || heldAssets.isNotEmpty) {
      throw StateError(
        'Auf diesem Konto liegen noch Positionen. Bitte sie zuerst verkaufen '
        'oder löschen.',
      );
    }
    final now = DateTime.now();
    await transaction(() async {
      // Orders on this account can no longer be booked.
      await (update(standingOrders)..where(
            (row) =>
                row.userId.equals(userId) &
                row.deletedAt.isNull() &
                (row.accountId.equals(id) | row.targetAccountId.equals(id)) &
                (row.endDate.isNull() |
                    row.endDate.isBiggerThanValue(
                      DateTime(now.year, now.month, now.day),
                    )),
          ))
          .write(
            StandingOrdersCompanion(
              endDate: Value(DateTime(now.year, now.month, now.day)),
              updatedAt: Value(now.toUtc()),
            ),
          );
      await (update(
        accounts,
      )..where((row) => row.id.equals(id) & row.userId.equals(userId))).write(
        AccountsCompanion(
          deletedAt: Value(now.toUtc()),
          updatedAt: Value(now.toUtc()),
        ),
      );
    });
    await captureNetWorth(userId);
  }
}
