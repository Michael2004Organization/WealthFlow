import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wealthflow/app/app_theme.dart';
import 'package:wealthflow/core/category_style.dart';

void main() {
  test('icons come from keywords in the category name', () {
    expect(CategoryStyle.icon('Lebensmittel'), Icons.shopping_basket_outlined);
    expect(CategoryStyle.icon('Kfz-Versicherung'), isNotNull);
    expect(CategoryStyle.icon('Gehalt'), Icons.payments_outlined);
    expect(CategoryStyle.icon('Sonstiges'), isNull);
    expect(CategoryStyle.icon(''), isNull);
  });

  testWidgets('a category keeps its colour, whatever the spelling', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    final palette = WealthColors.of(context).chart;
    final color = CategoryStyle.color(context, 'Miete');
    expect(palette, contains(color));
    expect(CategoryStyle.color(context, 'miete'), color);
  });
}
