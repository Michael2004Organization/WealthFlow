import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wealthflow/app/app_theme.dart';
import 'package:wealthflow/core/widgets/common_widgets.dart';

void main() {
  test('Händler-Kürzel', () {
    expect(merchantInitials('Rewe'), 'RE');
    expect(merchantInitials('Deutsche Bahn'), 'DB');
    expect(merchantInitials('dm-drogerie markt'), 'DD');
    expect(merchantInitials('X'), 'X');
    expect(merchantInitials('  '), '');
  });

  testWidgets('eine Feier kommt nur einmal', (tester) async {
    SharedPreferences.setMockInitialValues({});
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );

    await celebrateOnce(context, key: 'test', message: 'Geschafft');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('🎉 Geschafft'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    await tester.pump();

    await celebrateOnce(context, key: 'test', message: 'Geschafft');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('🎉 Geschafft'), findsNothing);
  });
}
