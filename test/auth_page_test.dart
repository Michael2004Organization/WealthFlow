import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wealthflow/app/app_theme.dart';
import 'package:wealthflow/core/providers.dart';
import 'package:wealthflow/features/auth/auth_page.dart';
import 'package:wealthflow_core/database/app_database.dart';

void main() {
  for (final size in [const Size(360, 740), const Size(1440, 900)]) {
    for (final dark in [false, true]) {
      testWidgets(
        'Anmeldeseite ohne Überlauf bei $size, ${dark ? 'dunkel' : 'hell'}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final database = AppDatabase.forTesting(NativeDatabase.memory());
          addTearDown(database.close);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [databaseProvider.overrideWithValue(database)],
              child: MaterialApp(
                theme: dark ? AppTheme.dark() : AppTheme.light(),
                home: const AuthPage(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'Anmelden');
          expect(find.text('Willkommen zurück'), findsOneWidget);
          expect(
            find.text('Dein Geld.\nKlar im Blick.'),
            size.width > 800 ? findsOneWidget : findsNothing,
          );

          await tester.tap(find.text('Registrieren'));
          await tester.pumpAndSettle();
          expect(find.text('Konto erstellen'), findsWidgets);
          expect(tester.takeException(), isNull, reason: 'Registrieren');
          expect(find.text('Mindestens 10 Zeichen'), findsOneWidget);

          await tester.enterText(
            find.widgetWithText(TextFormField, 'Passwort'),
            'Sommer2026!Wald',
          );
          await tester.pump();
          expect(find.text('Sehr gut'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
