import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wealthflow/core/providers.dart';
import 'package:wealthflow/features/finance/dividend_prompt.dart';

void main() {
  test('the monthly dividend goal is kept per user', () async {
    SharedPreferences.setMockInitialValues({
      'dividends.monthlyGoal.owner': 100.0,
    });
    final container = ProviderContainer(
      overrides: [currentUserIdProvider.overrideWithValue('owner')],
    );
    addTearDown(container.dispose);
    expect(await container.read(dividendGoalProvider.future), 100);

    final other = ProviderContainer(
      overrides: [currentUserIdProvider.overrideWithValue('someone')],
    );
    addTearDown(other.dispose);
    expect(await other.read(dividendGoalProvider.future), isNull);
  });
}
