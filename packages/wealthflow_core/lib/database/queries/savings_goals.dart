part of '../app_database.dart';

/// Sparziele.
extension SavingsGoalQueries on AppDatabase {
  Stream<List<SavingsGoal>> watchSavingsGoals(String userId) =>
      (select(savingsGoals)
            ..where((row) => row.userId.equals(userId) & row.deletedAt.isNull())
            ..orderBy([
              (row) => OrderingTerm.asc(row.targetDate.isNull()),
              (row) => OrderingTerm.asc(row.targetDate),
              (row) => OrderingTerm.asc(row.createdAt),
            ]))
          .watch();

  Future<void> saveSavingsGoal(SavingsGoalsCompanion value) async {
    if (value.targetAmount.value <= 0) {
      throw ArgumentError('Der Zielbetrag muss größer als 0 sein.');
    }
    if (value.savedAmount.present && value.savedAmount.value < 0) {
      throw ArgumentError('Der gesparte Betrag darf nicht negativ sein.');
    }
    await into(savingsGoals).insertOnConflictUpdate(value);
    _schedulePersist(value.userId.value);
  }

  Future<void> deleteSavingsGoal(String id, String userId) async {
    final now = DateTime.now().toUtc();
    await (update(
      savingsGoals,
    )..where((row) => row.id.equals(id) & row.userId.equals(userId))).write(
      SavingsGoalsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
    _schedulePersist(userId);
  }

  /// Brings back a row removed with [deleteSavingsGoal] (undo).
  Future<void> restoreSavingsGoal(String id, String userId) async {
    await (update(
      savingsGoals,
    )..where((row) => row.id.equals(id) & row.userId.equals(userId))).write(
      SavingsGoalsCompanion(
        deletedAt: const Value(null),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
    _schedulePersist(userId);
  }
}
