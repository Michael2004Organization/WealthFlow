import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wealthflow_core/database/app_database.dart';
import 'package:wealthflow_core/finance/savings_goal_progress.dart';

final _today = DateTime(2026, 5, 20, 14);

SavingsGoal _goal({double saved = 0, DateTime? date, String account = ''}) =>
    SavingsGoal(
      id: 'g',
      userId: 'u',
      name: 'Urlaub',
      targetAmount: 1200,
      targetDate: date,
      accountId: account,
      savedAmount: saved,
      createdAt: _today,
      updatedAt: _today,
    );

StandingOrder _order(double amount, String interval) => StandingOrder(
  id: interval,
  userId: 'u',
  accountId: 'giro',
  targetAccountId: 'spar',
  kind: 'saving',
  amount: amount,
  category: '',
  merchant: '',
  description: '',
  paymentMethod: '',
  interval: interval,
  dayOfMonth: 1,
  startDate: DateTime(2026),
  createdAt: _today,
  updatedAt: _today,
);

SavingsGoalProgress _progress(
  SavingsGoal goal, {
  List<StandingOrder> orders = const [],
}) => savingsGoalProgress(
  goal,
  accountBalances: const {'spar': 300},
  orders: orders,
  today: _today,
);

Future<AppDatabase> _open() async {
  final database = AppDatabase.forTesting(NativeDatabase.memory());
  await database.createUser(
    UsersCompanion.insert(
      id: 'u',
      email: 'u@example.test',
      displayName: 'u',
      passwordHash: 'hash',
      passwordSalt: 'salt',
      createdAt: _today,
      updatedAt: _today,
    ),
  );
  return database;
}

void main() {
  test('nötige Monatsrate bis zum Datum', () {
    final progress = _progress(_goal(saved: 200, date: DateTime(2026, 11, 1)));
    // Only five full months remain, June to October.
    expect(progress.monthsLeft, 5);
    expect(progress.neededPerMonth, 200);
    expect(progress.missingPerMonth, 200);
    expect(progress.ratio, closeTo(1 / 6, 1e-9));
  });

  test('Kontostand und Daueraufträge des Kontos zählen', () {
    final progress = _progress(
      _goal(account: 'spar', date: DateTime(2027, 5, 20)),
      orders: [_order(50, 'monthly'), _order(60, 'quarterly')],
    );
    expect(progress.saved, 300);
    expect(progress.neededPerMonth, 75);
    expect(progress.plannedPerMonth, 70);
    expect(progress.missingPerMonth, 5);
    expect(progress.reachedOn, DateTime(2027, 6));
  });

  test('erreicht, überfällig und ohne Datum', () {
    expect(_progress(_goal(saved: 1300)).reached, isTrue);
    expect(_progress(_goal(saved: 1300)).ratio, 1);
    final late = _progress(_goal(saved: 100, date: DateTime(2026, 5, 19)));
    expect(late.isOverdue(_today), isTrue);
    expect(_progress(_goal()).neededPerMonth, isNull);
  });

  test('Ziele kommen beim Abgleich mit, Löschen auch', () async {
    final a = await _open();
    final b = await _open();
    addTearDown(a.close);
    addTearDown(b.close);
    await a.saveSavingsGoal(_goal().toCompanion(false));
    await b.mergeUserData('u', await a.exportUserData('u'));
    expect((await b.watchSavingsGoals('u').first).single.name, 'Urlaub');
    await b.deleteSavingsGoal('g', 'u');
    await a.mergeUserData('u', await b.exportUserData('u'));
    expect(await a.watchSavingsGoals('u').first, isEmpty);
  });
}
